# ----- WezTerm system status publisher -----

function Test-DotfilesSystemStatusPublisherEnabled {
    if (-not (Test-DotfilesWezTermSession)) {
        return $false
    }

    if ($env:DOTFILES_NO_SYSTEM_STATUS -eq '1' -or $env:DOTFILES_NO_TEMPERATURE -eq '1') {
        return $false
    }

    return $true
}

function Get-DotfilesCpuTemperatureSnapshot {
    param(
        [Parameter(Mandatory = $true)]
        [string] $ProbeScript
    )

    . $ProbeScript

    return [pscustomobject]@{
        Temperature = Get-DotfilesCpuTemperatureSample
        Timestamp   = Get-Date -Format o
        Source      = 'powershell'
    }
}

function New-DotfilesCpuTemperaturePayload {
    param(
        [Parameter(Mandatory = $true)]
        [object] $Snapshot
    )

    if ($null -eq $Snapshot.Temperature) {
        return ''
    }

    return "$($Snapshot.Temperature)|$($Snapshot.Timestamp)|$($Snapshot.Source)"
}

function Publish-DotfilesCpuTemperatureSnapshot {
    param(
        [Parameter(Mandatory = $true)]
        [object] $Snapshot
    )

    $payload = New-DotfilesCpuTemperaturePayload -Snapshot $Snapshot
    Set-DotfilesWezTermUserVar -Name 'dotfiles_cpu_temperature' -Value $payload
}

function Publish-DotfilesCpuTemperature {
    param(
        [Parameter(Mandatory = $true)]
        [string] $ProbeScript
    )

    try {
        $snapshot = Get-DotfilesCpuTemperatureSnapshot -ProbeScript $ProbeScript
        Publish-DotfilesCpuTemperatureSnapshot -Snapshot $snapshot
    }
    catch {
        Write-DotfilesDebug -Component 'system-status' -Message $_.Exception.Message
    }
}

function Invoke-DotfilesCpuTemperatureTimerElapsed {
    param(
        [Parameter(Mandatory = $true)]
        [object] $Event
    )

    try {
        $probe = $Event.MessageData.ProbeScript
        $interval = [int] $Event.MessageData.IntervalSeconds

        if ($Event.Sender.Interval -ne ($interval * 1000)) {
            $Event.Sender.Interval = $interval * 1000
        }

        Publish-DotfilesCpuTemperature -ProbeScript $probe
    }
    catch {
        Write-DotfilesDebug -Component 'system-status' -Message $_.Exception.Message
    }
}

function Stop-DotfilesSystemStatusPublisher {
    Invoke-DotfilesOptional -Component 'system-status' -Script {
        $subscribers = @(
            Get-EventSubscriber -SourceIdentifier 'Dotfiles.SystemStatus.CpuTemperature' -ErrorAction SilentlyContinue
        )

        foreach ($subscriber in $subscribers) {
            $actionJob = $subscriber.Action
            Unregister-Event -SubscriptionId $subscriber.SubscriptionId -ErrorAction SilentlyContinue

            if ($null -ne $actionJob) {
                Remove-Job -Job $actionJob -Force -ErrorAction SilentlyContinue
            }
        }

        if ($null -ne $global:DotfilesSystemStatusTimer) {
            $global:DotfilesSystemStatusTimer.Stop()
            $global:DotfilesSystemStatusTimer.Dispose()
            $global:DotfilesSystemStatusTimer = $null
        }

        $global:DotfilesSystemStatusSubscriber = $null
    }
}

function Start-DotfilesSystemStatusPublisher {
    param(
        [Parameter()]
        [ValidateRange(5, 3600)]
        [int] $IntervalSeconds = 30,

        [Parameter()]
        [ValidateRange(1, 3600)]
        [int] $InitialDelaySeconds = 1
    )

    if (-not (Test-DotfilesSystemStatusPublisherEnabled)) {
        return
    }

    if ($null -ne $global:DotfilesSystemStatusTimer) {
        return
    }

    Stop-DotfilesSystemStatusPublisher

    $probeScript = $global:DotfilesPaths.CpuTemperatureProbe

    if (-not (Test-Path -LiteralPath $probeScript)) {
        Write-DotfilesDebug -Component 'system-status' -Message "CPU temperature probe is missing: $probeScript"
        return
    }

    Invoke-DotfilesOptional -Component 'system-status' -Script {
        $timer = [System.Timers.Timer]::new([Math]::Max($InitialDelaySeconds, 1) * 1000)
        $timer.AutoReset = $true
        $messageData = [pscustomobject]@{
            ProbeScript     = $probeScript
            IntervalSeconds = $IntervalSeconds
        }

        $subscriber = Register-ObjectEvent `
            -InputObject $timer `
            -EventName Elapsed `
            -SourceIdentifier 'Dotfiles.SystemStatus.CpuTemperature' `
            -MessageData $messageData `
            -Action {
                Invoke-DotfilesCpuTemperatureTimerElapsed -Event $Event
            }

        $global:DotfilesSystemStatusTimer = $timer
        $global:DotfilesSystemStatusSubscriber = $subscriber
        $timer.Start()
    }
}

Invoke-DotfilesOptional -Component 'system-status' -Script {
    Start-DotfilesSystemStatusPublisher
}
