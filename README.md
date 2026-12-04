# AegisRoot Bedrock

Self-protection for Windows 10 / 11 (Home included): a family-filtered encrypted DNS, a firewall
lock, browser policies and an on-device file screener, run by Windows itself so a standard user
cannot switch them off.

## Install

1. Download **AegisRoot-Bedrock-Setup.exe** (in this repository, click the file, then *Download raw file*).
2. Run it on the PC to protect, signed in to the account that is the administrator today.
   Windows SmartScreen may warn about an unsigned app: *More info* > *Run anyway*.
3. The Bedrock Installer window asks for the daily account, the Chrome profile to keep and a USB stick, then
   installs, creates two administrator accounts (one password only on the USB stick, one sealed and mailed to
   a person you trust after a delay) and turns the daily account into a standard user.

Check the download: its SHA256 is in `AegisRoot-Bedrock-Setup.exe.sha256`
(`Get-FileHash .\AegisRoot-Bedrock-Setup.exe`).

## Remove

Before the seal, the installer's *Abort* button removes everything. If that fails (or the PC has no internet after an
install), download **Remove-Bedrock.cmd** on any working PC, copy it over on a USB stick, double-click it and sign in
with an administrator when Windows asks. It puts the accounts back, removes every protection layer, deletes the Bedrock
folders and checks the internet. Restart afterwards. SmartScreen may warn: *More info* > *Run anyway*.
