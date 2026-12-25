<#
.SYNOPSIS
    Direct Windows WinRT BLE probe for the VITRO (Veepoo) screenless smart band.
    Requires no Python, Node, or third-party SDKs — built-in Windows PowerShell 5.1 only.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tools\vitro_probe.ps1
    powershell -ExecutionPolicy Bypass -File tools\vitro_probe.ps1 -Mode sync
    powershell -ExecutionPolicy Bypass -File tools\vitro_probe.ps1 -Mode live-hr -Seconds 10
    powershell -ExecutionPolicy Bypass -File tools\vitro_probe.ps1 -Mode live-spo2 -Seconds 15
    powershell -ExecutionPolicy Bypass -File tools\vitro_probe.ps1 -Mode vibrate
#>
param(
    [ValidateSet("probe", "live-hr", "live-spo2", "vibrate", "sync")]
    [string]$Mode = "probe",
    [string]$DeviceName = "VITRO",
    [int]$ScanSeconds = 10,
    [int]$Seconds = 15,
    [switch]$InitialPairFlag
)

$ErrorActionPreference = "Stop"

# Load WinRT Bluetooth types
Add-Type -AssemblyName System.Runtime.WindowsRuntime
[void][Windows.Devices.Bluetooth.BluetoothLEDevice, Windows.Devices.Bluetooth, ContentType=WindowsRuntime]
[void][Windows.Devices.Bluetooth.BluetoothCacheMode, Windows.Devices.Bluetooth, ContentType=WindowsRuntime]
[void][Windows.Devices.Bluetooth.Advertisement.BluetoothLEAdvertisementWatcher, Windows.Devices.Bluetooth, ContentType=WindowsRuntime]
[void][Windows.Devices.Bluetooth.GenericAttributeProfile.GattDeviceService, Windows.Devices.Bluetooth, ContentType=WindowsRuntime]
[void][Windows.Devices.Bluetooth.GenericAttributeProfile.GattCharacteristic, Windows.Devices.Bluetooth, ContentType=WindowsRuntime]
[void][Windows.Devices.Bluetooth.GenericAttributeProfile.GattClientCharacteristicConfigurationDescriptorValue, Windows.Devices.Bluetooth, ContentType=WindowsRuntime]
[void][Windows.Devices.Bluetooth.GenericAttributeProfile.GattWriteOption, Windows.Devices.Bluetooth, ContentType=WindowsRuntime]
[void][Windows.Devices.Bluetooth.GenericAttributeProfile.GattCommunicationStatus, Windows.Devices.Bluetooth, ContentType=WindowsRuntime]
[void][Windows.Devices.Enumeration.DeviceInformation, Windows.Devices.Enumeration, ContentType=WindowsRuntime]
[void][Windows.Storage.Streams.DataWriter, Windows.Storage.Streams, ContentType=WindowsRuntime]
[void][Windows.Storage.Streams.DataReader, Windows.Storage.Streams, ContentType=WindowsRuntime]
[void][Windows.Storage.Streams.IBuffer, Windows.Storage.Streams, ContentType=WindowsRuntime]

# Native C# bridge so WinRT MTA worker thread callbacks do not require a PowerShell runspace
if (-not ("VitroWinRTBridge" -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Collections.Concurrent;
using System.Linq.Expressions;
using System.Reflection;

public static class VitroWinRTBridge
{
    public static ConcurrentQueue<byte[]> RxQueue = new ConcurrentQueue<byte[]>();
    public static ConcurrentQueue<string> AdvQueue = new ConcurrentQueue<string>();
    public static volatile string LastError = null;
    public static Type DataReaderType = null;

    public static void OnValueChanged(object sender, object args)
    {
        try
        {
            var bufProp = args.GetType().GetProperty("CharacteristicValue");
            if (bufProp == null) return;
            var buf = bufProp.GetValue(args, null);
            if (buf == null) return;

            var drType = DataReaderType ?? Type.GetType("Windows.Storage.Streams.DataReader, Windows.Storage.Streams, ContentType=WindowsRuntime");
            var fromBuf = drType.GetMethod("FromBuffer", BindingFlags.Public | BindingFlags.Static);
            var reader = fromBuf.Invoke(null, new object[] { buf });
            var lenProp = reader.GetType().GetProperty("UnconsumedBufferLength");
            uint len = Convert.ToUInt32(lenProp.GetValue(reader, null));
            byte[] bytes = new byte[len];
            var readBytes = reader.GetType().GetMethod("ReadBytes", new Type[] { typeof(byte[]) });
            readBytes.Invoke(reader, new object[] { bytes });
            RxQueue.Enqueue(bytes);
        }
        catch (Exception ex)
        {
            LastError = "OnValueChanged: " + ex.ToString();
        }
    }

    public static void OnAdvReceived(object sender, object args)
    {
        try
        {
            var addrProp = args.GetType().GetProperty("BluetoothAddress");
            var advProp = args.GetType().GetProperty("Advertisement");
            if (addrProp == null || advProp == null) return;
            ulong addr = Convert.ToUInt64(addrProp.GetValue(args, null));
            var adv = advProp.GetValue(args, null);
            string localName = "";
            if (adv != null)
            {
                var nameProp = adv.GetType().GetProperty("LocalName");
                if (nameProp != null)
                {
                    object val = nameProp.GetValue(adv, null);
                    if (val != null) localName = val.ToString();
                }
            }
            AdvQueue.Enqueue(addr.ToString("X12") + "|" + localName);
        }
        catch (Exception ex)
        {
            LastError = "OnAdvReceived: " + ex.ToString();
        }
    }

    public static Delegate MakeHandler(Type delegateType, string methodName)
    {
        var invoke = delegateType.GetMethod("Invoke");
        var ps = invoke.GetParameters();
        var p0 = Expression.Parameter(ps[0].ParameterType, "s");
        var p1 = Expression.Parameter(ps[1].ParameterType, "a");
        var target = typeof(VitroWinRTBridge).GetMethod(methodName, BindingFlags.Public | BindingFlags.Static);
        var call = Expression.Call(
            target,
            Expression.Convert(p0, typeof(object)),
            Expression.Convert(p1, typeof(object))
        );
        return Expression.Lambda(delegateType, call, p0, p1).Compile();
    }
}
"@
}
[VitroWinRTBridge]::DataReaderType = [Windows.Storage.Streams.DataReader]
[VitroWinRTBridge]::LastError = $null

$script:ServiceUuid = [Guid]"f0080001-0451-4000-b000-000000000000"
$script:NotifyUuid  = [Guid]"f0080002-0451-4000-b000-000000000000"
$script:WriteUuid   = [Guid]"f0080003-0451-4000-b000-000000000000"

$asTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq "AsTask" -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
})[0]

function Await-Op($op, [Type]$ResultType, [int]$TimeoutMs = 12000) {
    $task = $asTaskGeneric.MakeGenericMethod($ResultType).Invoke($null, @($op))
    if (-not $task.Wait($TimeoutMs)) {
        throw "WinRT async operation timed out after ${TimeoutMs}ms ($($ResultType.Name))"
    }
    return $task.Result
}

function Format-Hex([byte[]]$bytes) {
    return ($bytes | ForEach-Object { $_.ToString("X2") }) -join " "
}

function Pad-Packet([byte[]]$payload) {
    $frame = New-Object byte[] 20
    $copyLen = [Math]::Min($payload.Length, 20)
    [Array]::Copy($payload, 0, $frame, 0, $copyLen)
    return $frame
}

function Build-AuthPacket([bool]$isPair) {
    $now = Get-Date
    $yHi = [byte](($now.Year -shr 8) -band 0xFF)
    $yLo = [byte]($now.Year -band 0xFF)
    $tzOffsetMinutes = [int][System.TimeZoneInfo]::Local.GetUtcOffset($now).TotalMinutes
    $tzQuarters = [int]($tzOffsetMinutes / 15)
    $tzByte = [byte]($tzQuarters -band 0xFF)
    $pairByte = if ($isPair) { [byte]0x00 } else { [byte]0x01 }
    return Pad-Packet ([byte[]]@(
        0xA1, 0x00, 0x00, 0x00,
        $yHi, $yLo, [byte]$now.Month, [byte]$now.Day,
        [byte]$now.Hour, [byte]$now.Minute, [byte]$now.Second,
        0x00, $pairByte, $tzByte
    ))
}

function Build-TimeSyncPacket {
    $now = Get-Date
    $yHi = [byte](($now.Year -shr 8) -band 0xFF)
    $yLo = [byte]($now.Year -band 0xFF)
    return Pad-Packet ([byte[]]@(
        0xA5, $yHi, $yLo, [byte]$now.Month, [byte]$now.Day,
        [byte]$now.Hour, [byte]$now.Minute, [byte]$now.Second,
        0x01, 0x00
    ))
}

function Decode-Packet([byte[]]$b) {
    if ($b.Length -eq 0) { return "EMPTY" }
    $op = $b[0]
    switch ($op) {
        0xA1 {
            $acks = @{ 0="verifyNotPass"; 1="pass"; 2="setupFail"; 3="setupOK"; 4="readFail"; 5="readOK"; 6="verified" }
            $ackText = if ($acks.ContainsKey([int]$b[3])) { $acks[[int]$b[3]] } else { "code=$($b[3])" }
            $devId = ([int]$b[4] -shl 8) -bor [int]$b[5]
            $fw = "{0:X2}.{1:X2}.{2:X2}.{3:X2}-{4}" -f $b[6], $b[7], $b[8], $b[9], $devId
            $mac = "{0:X2}:{1:X2}:{2:X2}:{3:X2}:{4:X2}:{5:X2}" -f $b[17], $b[16], $b[15], $b[14], $b[13], $b[12]
            return "AUTH ack=$ackText fw=$fw mac=$mac wearFlag=$($b[19])"
        }
        0xA0 {
            $modes = @{ 0="normal"; 1="charging"; 2="lowPressure"; 3="full" }
            $mode = if ($modes.ContainsKey([int]$b[1])) { $modes[[int]$b[1]] } else { "$($b[1])" }
            $isPct = ($b[5] -ne 0)
            $unit = if ($isPct) { "%" } else { "lvl/4" }
            return "BATTERY mode=$mode value=$($b[6])$unit voltageOK=$($b[7] -eq 1)"
        }
        0xA5 {
            return "TIME_SYNC success=$($b[1] -eq 1)"
        }
        0xA6 {
            $yr = ([int]$b[1] -shl 8) -bor [int]$b[2]
            return ("TIME_READ {0:D4}-{1:D2}-{2:D2} {3:D2}:{4:D2}:{5:D2} fmt={6}" -f $yr, $b[3], $b[4], $b[5], $b[6], $b[7], $b[8])
        }
        0xA8 {
            $steps = ([uint32]$b[1] -shl 24) -bor ([uint32]$b[2] -shl 16) -bor ([uint32]$b[3] -shl 8) -bor ([uint32]$b[4])
            return "STEPS day=$($b[5]) steps=$steps"
        }
        0xD8 {
            $steps = [BitConverter]::ToUInt32($b, 2)
            $dist  = [BitConverter]::ToUInt32($b, 6)
            $cal   = [BitConverter]::ToUInt32($b, 10)
            return "SUMMARY day=$($b[1]) steps=$steps dist=${dist}m kcal=$cal"
        }
        0xD0 {
            $worn = ($b[1] -ne 1)
            return "LIVE_HR bpm=$($b[1]) state=$($b[2]) watchState=$($b[5]) worn=$worn"
        }
        0x80 {
            $worn = ($b[3] -ne 1)
            return "LIVE_SPO2 spo2=$($b[3])% state=$($b[2]) worn=$worn"
        }
        0xB5 {
            return "FIND_BAND cmd=0x$($b[1].ToString('X2')) status=$($b[2])"
        }
        0xB8 {
            $pkg = $b[19]
            if ($pkg -eq 0) {
                return "SWITCH_PKG1 metric=$($b[2]) time24h=$($b[3]) autoHR=$($b[4]) autoBP=$($b[5]) autoHRV=$($b[12]) autoPPG=$($b[16])"
            } else {
                return "SWITCH_PKG2 autoTemp=$($b[4]) tempUnit=$($b[5]) pressure=$($b[9])"
            }
        }
        0xE0 {
            return "SLEEP_CHUNK rem=$($b[1]) valid=$($b[2]) day=$($b[3]) len=$($b.Length)"
        }
        0xDF {
            if ($b[1] -eq 0xFF -and $b[2] -eq 0xFF) {
                return "DAILY_END"
            }
            $pkg = [BitConverter]::ToUInt16($b, 1)
            return "DAILY_CHUNK pkg=$pkg sub=$($b[3]) len=$($b.Length)"
        }
        default {
            return "OPCODE 0x$($op.ToString('X2'))"
        }
    }
}

function Find-VitroDevice([string]$name, [int]$seconds) {
    # 1. Try paired BLE devices first
    try {
        $selector = [Windows.Devices.Bluetooth.BluetoothLEDevice]::GetDeviceSelectorFromPairingState($true)
        $devices = Await-Op ([Windows.Devices.Enumeration.DeviceInformation]::FindAllAsync($selector)) ([Windows.Devices.Enumeration.DeviceInformationCollection]) 5000
        foreach ($d in $devices) {
            if ($d.Name -and $d.Name.ToUpper().Contains($name.ToUpper())) {
                Write-Host "[Found paired] $($d.Name) ($($d.Id))" -ForegroundColor Cyan
                $dev = Await-Op ([Windows.Devices.Bluetooth.BluetoothLEDevice]::FromIdAsync($d.Id)) ([Windows.Devices.Bluetooth.BluetoothLEDevice]) 8000
                if ($dev) { return $dev }
            }
        }
    } catch {
        Write-Host "[Paired lookup skipped] $($_.Exception.Message)" -ForegroundColor DarkGray
    }

    # 2. Active BLE Advertisement scan via C# bridge
    Write-Host "[Scanning] Looking for BLE device '$name' for up to ${seconds}s..." -ForegroundColor Cyan
    $watcher = New-Object Windows.Devices.Bluetooth.Advertisement.BluetoothLEAdvertisementWatcher
    $watcher.ScanningMode = [Windows.Devices.Bluetooth.Advertisement.BluetoothLEScanningMode]::Active
    $advEvt = $watcher.GetType().GetEvent("Received")
    $advHandler = [VitroWinRTBridge]::MakeHandler($advEvt.EventHandlerType, "OnAdvReceived")
    $advToken = $watcher.add_Received($advHandler)

    $foundAddr = [uint64]0
    $foundName = ""
    $targetUpper = $name.ToUpper()

    try {
        $watcher.Start()
        $deadline = (Get-Date).AddSeconds($seconds)
        while ((Get-Date) -lt $deadline -and $foundAddr -eq 0) {
            $entry = $null
            while ([VitroWinRTBridge]::AdvQueue.TryDequeue([ref]$entry)) {
                $parts = $entry -split '\|', 2
                if ($parts.Length -eq 2 -and $parts[1] -and $parts[1].ToUpper().Contains($targetUpper)) {
                    $foundAddr = [Convert]::ToUInt64($parts[0], 16)
                    $foundName = $parts[1]
                    break
                }
            }
            Start-Sleep -Milliseconds 150
        }
    } finally {
        $watcher.Stop()
        $watcher.remove_Received($advToken)
    }

    if ($foundAddr -eq 0) { return $null }

    Write-Host "[Found advert] $foundName addr=0x$($foundAddr.ToString('X12'))" -ForegroundColor Green
    return Await-Op ([Windows.Devices.Bluetooth.BluetoothLEDevice]::FromBluetoothAddressAsync($foundAddr)) ([Windows.Devices.Bluetooth.BluetoothLEDevice]) 10000
}

function Send-Command($char, [byte[]]$bytes, [string]$label) {
    $writer = New-Object Windows.Storage.Streams.DataWriter
    $writer.WriteBytes($bytes)
    $buf = $writer.DetachBuffer()
    $m = [Windows.Devices.Bluetooth.GenericAttributeProfile.GattCharacteristic].GetMethod(
        "WriteValueAsync",
        [Type[]]@([Windows.Storage.Streams.IBuffer], [Windows.Devices.Bluetooth.GenericAttributeProfile.GattWriteOption])
    )
    $op = $m.Invoke($char, @($buf, [Windows.Devices.Bluetooth.GenericAttributeProfile.GattWriteOption]::WriteWithoutResponse))
    $status = Await-Op $op ([Windows.Devices.Bluetooth.GenericAttributeProfile.GattCommunicationStatus]) 8000
    Write-Host ("  TX [{0}] {1} ({2})" -f $label, (Format-Hex $bytes), $status) -ForegroundColor Yellow
}

function Pump-Rx([int]$WaitMs) {
    $end = (Get-Date).AddMilliseconds($WaitMs)
    $count = 0
    while ((Get-Date) -lt $end) {
        $pkt = $null
        while ([VitroWinRTBridge]::RxQueue.TryDequeue([ref]$pkt)) {
            $count++
            $hex = Format-Hex $pkt
            $dec = Decode-Packet $pkt
            Write-Host ("  RX {0}  =>  {1}" -f $hex, $dec) -ForegroundColor Green
        }
        if ([VitroWinRTBridge]::LastError) {
            Write-Host ("  [Bridge Error] " + [VitroWinRTBridge]::LastError) -ForegroundColor Red
            [VitroWinRTBridge]::LastError = $null
        }
        Start-Sleep -Milliseconds 40
    }
    return $count
}

# ---- Main ----
Write-Host "=== VITRO Direct WinRT BLE Probe (mode=$Mode) ===" -ForegroundColor Magenta

# Clear stale queue items
$discard = $null
while ([VitroWinRTBridge]::RxQueue.TryDequeue([ref]$discard)) {}

$device = Find-VitroDevice -name $DeviceName -seconds $ScanSeconds
if (-not $device) {
    Write-Host "[BLOCKED] Could not find '$DeviceName'. Make sure nRF Connect / G Band is DISCONNECTED on your iPhone." -ForegroundColor Red
    exit 2
}

Write-Host "[Opening uncached GATT] $($device.Name) | Addr=0x$($device.BluetoothAddress.ToString('X12'))" -ForegroundColor Cyan

$svcResult = Await-Op ($device.GetGattServicesForUuidAsync($script:ServiceUuid, [Windows.Devices.Bluetooth.BluetoothCacheMode]::Uncached)) ([Windows.Devices.Bluetooth.GenericAttributeProfile.GattDeviceServicesResult]) 12000
if ($svcResult.Status -ne [Windows.Devices.Bluetooth.GenericAttributeProfile.GattCommunicationStatus]::Success -or $svcResult.Services.Count -eq 0) {
    Write-Host "[ERROR] Service F0080001 not found (status=$($svcResult.Status), conn=$($device.ConnectionStatus))" -ForegroundColor Red
    exit 3
}
$service = $svcResult.Services[0]
Write-Host "[Connected] $($device.Name) | ConnectionStatus=$($device.ConnectionStatus) | Service=F0080001" -ForegroundColor Green

$chrResult = Await-Op ($service.GetCharacteristicsAsync([Windows.Devices.Bluetooth.BluetoothCacheMode]::Uncached)) ([Windows.Devices.Bluetooth.GenericAttributeProfile.GattCharacteristicsResult]) 12000
if ($chrResult.Status -ne [Windows.Devices.Bluetooth.GenericAttributeProfile.GattCommunicationStatus]::Success) {
    Write-Host "[ERROR] GetCharacteristicsAsync failed (status=$($chrResult.Status))" -ForegroundColor Red
    exit 4
}
$notifyChar = $chrResult.Characteristics | Where-Object { $_.Uuid -eq $script:NotifyUuid } | Select-Object -First 1
$writeChar  = $chrResult.Characteristics | Where-Object { $_.Uuid -eq $script:WriteUuid } | Select-Object -First 1

if (-not $notifyChar -or -not $writeChar) {
    Write-Host "[ERROR] Required F0080002 / F0080003 characteristics missing." -ForegroundColor Red
    exit 4
}

# Subscribe using native C# WinRT delegate bridge
$vcEvt = $notifyChar.GetType().GetEvent("ValueChanged")
$notifyHandler = [VitroWinRTBridge]::MakeHandler($vcEvt.EventHandlerType, "OnValueChanged")
$notifyToken = $notifyChar.add_ValueChanged($notifyHandler)

$cccdStatus = Await-Op ($notifyChar.WriteClientCharacteristicConfigurationDescriptorAsync([Windows.Devices.Bluetooth.GenericAttributeProfile.GattClientCharacteristicConfigurationDescriptorValue]::Notify)) ([Windows.Devices.Bluetooth.GenericAttributeProfile.GattCommunicationStatus]) 10000
Write-Host "[Notify F0080002] CCCD=$cccdStatus" -ForegroundColor Cyan

if ($cccdStatus -ne [Windows.Devices.Bluetooth.GenericAttributeProfile.GattCommunicationStatus]::Success) {
    Write-Host "[BLOCKED] CCCD subscription failed ($cccdStatus)." -ForegroundColor Yellow
    try { $notifyChar.remove_ValueChanged($notifyToken) } catch {}
    exit 2
}

try {
    # Always authenticate first
    Send-Command $writeChar (Build-AuthPacket -isPair $InitialPairFlag.IsPresent) "AUTH 0xA1"
    [void](Pump-Rx 1500)

    switch ($Mode) {
        "probe" {
            Send-Command $writeChar (Pad-Packet @([byte]0xA0, [byte]0x00)) "BATTERY 0xA0"
            [void](Pump-Rx 900)
            Send-Command $writeChar (Pad-Packet @([byte]0xA6, [byte]0x00)) "READ_TIME 0xA6"
            [void](Pump-Rx 900)
            Send-Command $writeChar (Pad-Packet @([byte]0xD8, [byte]0x00)) "SUMMARY_TODAY 0xD8"
            [void](Pump-Rx 900)
            Send-Command $writeChar (Pad-Packet @([byte]0xA8, [byte]0x00)) "STEPS_TODAY 0xA8"
            [void](Pump-Rx 900)
            Send-Command $writeChar (Pad-Packet @([byte]0xB8, [byte]0x02)) "SWITCHES 0xB8"
            [void](Pump-Rx 1800)
        }
        "sync" {
            Send-Command $writeChar (Build-TimeSyncPacket) "SYNC_TIME 0xA5"
            [void](Pump-Rx 800)
            Send-Command $writeChar (Pad-Packet @([byte]0xA0, [byte]0x00)) "BATTERY 0xA0"
            [void](Pump-Rx 800)
            Send-Command $writeChar (Pad-Packet @([byte]0xD8, [byte]0x00)) "SUMMARY_TODAY 0xD8"
            [void](Pump-Rx 800)
            Send-Command $writeChar (Pad-Packet @([byte]0xE0, [byte]0x00)) "SLEEP_TODAY 0xE0"
            [void](Pump-Rx 1800)
            Send-Command $writeChar (Pad-Packet @([byte]0xDF, [byte]0x01, [byte]0x00, [byte]0x00, [byte]0x00)) "DAILY_TODAY 0xDF pkg=1"
            [void](Pump-Rx 14000)
        }
        "live-hr" {
            Send-Command $writeChar (Pad-Packet @([byte]0xD0, [byte]0x01)) "HR_START 0xD0"
            Write-Host "[Live HR] Streaming for ${Seconds}s..." -ForegroundColor Cyan
            [void](Pump-Rx ($Seconds * 1000))
            Send-Command $writeChar (Pad-Packet @([byte]0xD0, [byte]0x00)) "HR_STOP 0xD0"
            [void](Pump-Rx 800)
        }
        "live-spo2" {
            Send-Command $writeChar (Pad-Packet @([byte]0x80, [byte]0x01, [byte]0x00)) "SPO2_START 0x80"
            Write-Host "[Live SpO2] Streaming for ${Seconds}s..." -ForegroundColor Cyan
            [void](Pump-Rx ($Seconds * 1000))
            Send-Command $writeChar (Pad-Packet @([byte]0x80, [byte]0x02, [byte]0x00)) "SPO2_STOP 0x80"
            [void](Pump-Rx 800)
        }
        "vibrate" {
            Send-Command $writeChar (Pad-Packet @([byte]0xB5, [byte]0x0A)) "FIND_START 0xB5"
            [void](Pump-Rx 3000)
            Send-Command $writeChar (Pad-Packet @([byte]0xB5, [byte]0x0B)) "FIND_STOP 0xB5"
            [void](Pump-Rx 600)
        }
    }
} finally {
    try { $notifyChar.remove_ValueChanged($notifyToken) } catch {}
    try { if ($service -and ($service -is [IDisposable])) { $service.Dispose() } } catch {}
    try { if ($device -and ($device -is [IDisposable])) { $device.Dispose() } } catch {}
    Write-Host "[Done]" -ForegroundColor Cyan
}
