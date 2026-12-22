<#
  Gives a distributor record a DEALER login for the ES Distributor App.

  Run it against your LOCAL backend (npm run start:dev in /backend):

    .\tools\make-dealer.ps1 -Mobile 9800000001
    .\tools\make-dealer.ps1 -Mobile 9800000001 -Api http://localhost:5100/api -Admin admin@ecosor.example

  It asks for the admin password, finds the distributor record by mobile number,
  turns its portal access on with the "dealer" role and prints the temporary
  password. It only works while the record has no login yet; a record that is
  already a distributor login keeps that role.
#>
param(
  [Parameter(Mandatory = $true)][string]$Mobile,
  [string]$Api = 'http://localhost:5100/api',
  [string]$Admin = 'admin@ecosor.example'
)

$ErrorActionPreference = 'Stop'
$secure = Read-Host "Password for $Admin" -AsSecureString
$password = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure))

$login = Invoke-RestMethod -Method Post -Uri "$Api/v1/auth/login" -ContentType 'application/json' `
  -Body (@{ identifier = $Admin; password = $password } | ConvertTo-Json)
$headers = @{ Authorization = "Bearer $($login.data.token)" }

$rows = (Invoke-RestMethod -Uri "$Api/v1/distributors?search=$Mobile&limit=20" -Headers $headers).data
$match = @($rows | Where-Object { $_.mobile -like "*$Mobile*" })
if ($match.Count -eq 0) { throw "No distributor record with mobile $Mobile. Create it first in the admin dashboard." }
if ($match.Count -gt 1) { throw "More than one record matches $Mobile. Use the full 10 digit number." }
$d = $match[0]

$result = Invoke-RestMethod -Method Post -Uri "$Api/v1/distributors/$($d.id)/portal-access" -Headers $headers `
  -ContentType 'application/json' -Body (@{ enabled = $true; role = 'dealer' } | ConvertTo-Json)

Write-Host ''
Write-Host "Dealer login ready for $($d.firmName)" -ForegroundColor Green
Write-Host "  Mobile   : $($d.mobile)"
if ($result.data.temporaryPassword) { Write-Host "  Password : $($result.data.temporaryPassword)  (temporary)" }
else { Write-Host '  Password : the login already existed; use its current password.' }
