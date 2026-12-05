# AegisRoot Bedrock

Self-protection for Windows 10 / 11 (Home included) against adult content and the workarounds that lead to it.
Everything is enforced by Windows itself (SYSTEM tasks, machine policies, file permissions), so the daily account, a
standard user, cannot switch it off. There is no pause button: loosening Bedrock means uninstalling it with an
administrator password that, after setup, nobody on the PC knows.

**Rule of thumb: tightening is instant, loosening is slow and needs someone other than you.**

## Install

1. Download **AegisRoot-Bedrock-Setup.exe** (click the file, then *Download raw file*).
2. Run it on the PC to protect, signed in to the account that is the administrator today.
   Windows SmartScreen may warn about an unsigned app: *More info* > *Run anyway*.
3. The Bedrock Installer window walks through three steps: **Install**, **Checks**, **Seal** (or **Abort**). See below.

Check the download: its SHA256 is in `AegisRoot-Bedrock-Setup.exe.sha256` (`Get-FileHash .\AegisRoot-Bedrock-Setup.exe`).

## What the installer does

| Step | What happens |
|---|---|
| **Install** | Asks for the daily account, the one Chrome profile to keep and a USB stick. Installs every layer below, installs the Visual C++ runtime if the PC's is too old, deletes leftover sign-in accounts and orphan profiles, and turns the daily account into a **standard user**. |
| **Accounts** | Two administrator accounts, each with a random password nobody sees: the **USB admin** (password written only to the USB stick: hand it to someone you trust, unopened) and the **sealed admin** (password mailed later, see Seal). Either can reset the other, so a lost stick or a failed mail never locks the PC for good. |
| **Checks** | The full protection check and a hardening audit (can the daily account become admin?), then 5 live tests proven from the logs (for example: an NSFW test file is deleted, a banned installer is removed). Failed checks are listed in red; going on despite one needs an extra, logged tick. |
| **Seal** | Pick the sealed admin, a guardian e-mail address (plus an optional backup address) and an exact release time **2 minutes to 90 days** ahead. A test mail (no password inside) goes to the guardian first. Then the password is sealed: at the release time it is mailed to the guardian and every copy is wiped from the sending mailbox. The time cannot be changed once sealed. |
| **Abort** | Before the seal: removes everything and puts the accounts back. |

## Protection layers

### 1. Filtered, encrypted DNS
- Every network adapter uses Cloudflare Family and CleanBrowsing Adult Filter over **DNS-over-HTTPS**, with no unencrypted fallback.
- A local DoH proxy (dnscrypt-proxy) to the same filtered servers backs it up.

### 2. Firewall lock
- Plain DNS (port 53) and DNS-over-TLS (port 853) are blocked: no app can ask an unfiltered resolver.
- Known unfiltered DoH servers are blocked by address.
- BitTorrent traffic is allowed only for Transmission installed in `Program Files`.

### 3. Chrome policies (machine-wide)
- Chrome is the only browser. **Incognito and guest mode are off.** Only the chosen Chrome profile may run: any other profile is closed within 1-2 s, removed from Chrome's profile list and locked.
- **SafeSearch** forced on Google, Bing and DuckDuckGo; YouTube in **strict Restricted Mode**; Chrome's secure DNS forced to the filtered servers.
- URL blocklist: adult sites, video streaming platforms and live streams, pirate / anime streaming, NSFW torrent sites, GIF hosts, image-search hover previews, AI image / video generators, alternative frontends (YouTube, Reddit, X, TikTok, Instagram mirrors).
- Force-installed extensions that cannot be removed or disabled: **HaramBlur** (blurs images), **uBlock Origin Lite** (ads), **FocusTube** (YouTube **audio only**, locked on).
- Developer tools off on YouTube.
- **Audio is never blocked**: music, podcasts, radio and YouTube audio stay open.

### 4. Hosts file
- SafeSearch addresses for the big search engines.
- Sinkholes for adult domains, mixed adult-media CDNs, GIF hosts, video streaming, pirate streaming, NSFW torrent sites, public unfiltered DoH hostnames and NSFW downloaders.
- Standard users cannot write the hosts file.

### 5. App blocks
- Other browsers (Edge, Firefox, Brave, Opera, ...), video streaming apps and players (Netflix, Apple TV, Stremio, Kodi, Plex, ...), video downloaders / rippers and every torrent client except Transmission **cannot start**.

### 6. Installer Guard
- New programs need no password: the daily account installs into its own folders. Nothing machine-wide can be installed without an administrator.
- Every program file that appears on any drive (`.exe .msi .msix .appx .bat .cmd .lnk ...`) is checked. A file in a **blocked category** is moved to an admin-only quarantine at once:
  adult software, web browsers, VPN / proxy, torrent clients, video downloaders, virtual machines / emulators, DNS tools, streaming apps.
- Decision order (first match wins): administrator-blocked file > administrator-approved file > signed by an allowed publisher (Google = Chrome) > blocked publisher > blocked category > **allow**.
- Categories are fixed in the code. A wrong block is released only by an administrator.

### 7. NSFW file screener (on-device AI)
- A SYSTEM service watches **every fixed and removable drive**, plus iCloud and OneDrive folders.
- Every new image, video, GIF or archive is **held unreadable** until it has been screened. Nothing leaves the PC; the log holds file names and reasons only, never pictures.
- Checks, fastest first:
  1. **Name**: the file name against an NSFW term list; redgifs / gfycat style names.
  2. **Origin**: the page a download came from (recorded by the browser) against the same list, so a renamed image from an NSFW page is caught.
  3. **Content**: NudeNet on the image (tall or wide images such as phone screenshots also in overlapping windows), 12 frames of a video, every file inside zip / rar / 7z / tar archives.
- **Deleted at once**: exposed or covered (underwear, swimwear) breasts, buttocks and genitals scoring 0.45 or more; the same body part at 0.40+ confirmed across three views of one image; a video with two explicit frames or one very strong (0.80+) frame. Swimwear and underwear photos are deleted too: an accepted cost.
- Files still downloading are screened once finished. Tiny images (under 120 px) are skipped.
- **Fails closed**: if the AI runtime is missing or a file cannot be read, the file stays held, never released.
- At install, the daily account's own folders (Downloads, Desktop, Documents, Pictures, Videos, OneDrive) are swept for the last day.

### 8. Window title guard and strike lock-out
- In every signed-in session, once a second, the title of the window in front is checked against the NSFW term list (only when it changes; no screenshots, nothing about the screen is stored).
- **A hit closes it**: in Chrome the tab (Ctrl+W), in any other program the window.
- **Strike lock-out: 3 closes within 10 minutes lock the PC for 10 minutes.** The account is sent to the lock screen and locked again every second until the 10 minutes are over, also after signing out or restarting.
- Rules:
  - A second try on the same stubborn window is not a new strike.
  - Titles with *addiction*, *nofap* or *recovery* stay open; the word *nsfw* alone does not count.
  - Code editors, terminals and Notepad are never closed.
  - Strikes and the lock-out are counted per account.

### 9. Torrents (Transmission only, screened)
- Transmission, installed by an administrator in `Program Files`, is the one allowed client (it has no built-in search).
- Its download folder is forced into a screening folder; a changed setting closes the client and fixes it.
- `.torrent` titles and file lists are name-checked; NSFW torrents are deleted and removed from the client.
- A finished torrent is screened, then moved to `Downloads\Torrents`. Opening an unfinished download in another program (streaming it in a player) closes that program and deletes the download.

### 10. Self-healing
- An enforcer task re-applies every layer at startup, at sign-in and every 5 minutes.
- A SYSTEM watchdog keeps the Chrome profile lock, the file screener, the title guard and the Installer Guard running.
- All scripts live in an admin-only folder; settings come only from there, never from anything the daily account can write.
- The daily account sees a read-only status page (protection tiles, screener and Installer Guard counts, the seal date).

## Remove

Before the seal, the installer's *Abort* button removes everything. If that fails (or the PC has no internet after an
install), download **Remove-Bedrock.cmd** on any working PC, copy it over on a USB stick, double-click it and sign in
with an administrator when Windows asks. It puts the accounts back, removes every protection layer, deletes the Bedrock
folders and checks the internet. Restart afterwards. SmartScreen may warn: *More info* > *Run anyway*.

## Recent changes

- **Installer**: readable check output; failed checks listed in red and no longer a dead end (logged override).
- **Remove-Bedrock.cmd**: standalone removal for a PC the installer could not clean (accounts back, every adapter on automatic DNS, leftover tasks and firewall rules gone).
- **Guardian mail**: the guardian gets only the test mail and the password mail (no more outage alerts).
- **Fresh laptops**: Visual C++ runtime installed when too old (the screener needs it); accounts always split; patient checks.
- **Chrome**: profile lock works on a brand-new Chrome.
- **Windows 10 Home** support; single-file installer built on a clean GitHub runner.
- **Screener**: phone screenshots screened in windows; iCloud / OneDrive files screened; download origin checked; partial nudity and redgifs / gfycat files caught; TypeScript `.ts` files no longer mistaken for video.
- **Video, not audio**: video streaming blocked, music / podcasts / radio open, YouTube audio-only through FocusTube.
