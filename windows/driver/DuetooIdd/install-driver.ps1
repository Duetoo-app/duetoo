# Spec 035 — Helper to install/uninstall DuetooIdd virtual display driver (beta QA).
param(
    [ValidateSet("Install", "Uninstall", "Status")]
    [string]$Action = "Status",
    [string]$InfPath = ""
)

$ErrorActionPreference = "Stop"

switch ($Action) {
    "Status" {
        pnputil /enum-drivers | Select-String -Pattern "DuetooIdd" -Context 0,3
    }
    "Install" {
        if (-not $InfPath -or -not (Test-Path $InfPath)) {
            throw "Provide a valid -InfPath pointing to DuetooIdd.inf."
        }
        pnputil /add-driver $InfPath /install
    }
    "Uninstall" {
        Write-Host "Remove DuetooIdd from Device Manager or via: pnputil /delete-driver oemXX.inf /uninstall"
    }
}
