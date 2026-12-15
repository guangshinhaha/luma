<p align="center">
  <img src="Docs/Icon.png" width="104" height="104" alt="">
</p>

<h1 align="center">Luma</h1>

<p align="center"><strong>A personal secretary for your Mac.</strong><br>
Start the day with a plan, catch follow-ups in your inbox, and hand off web research.<br>
Local AI included. No account or API key required to get started.</p>

<p align="center">
  <a href="https://github.com/guangshinhaha/luma/releases/latest/download/Luma.dmg"><strong>Download Luma for Mac (.dmg)</strong></a>
  &nbsp; · &nbsp; <a href="#install">Install</a>
  &nbsp; · &nbsp; <a href="Docs/Connections.md">Connect work accounts</a>
  &nbsp; · &nbsp; <a href="Docs/Privacy.md">Privacy</a>
</p>
<p align="center">Apple silicon (M1 or newer) · macOS 14 Sonoma or later · About 1.1 GB, model included</p>

> **What changed in 1.1**<br>
> Chat and document analysis still run offline. Web tasks, work connections and optional OpenAI requests can now go online. Luma reviews web requests by default. To keep the app offline, turn on **Settings → Pause web, connectors and OpenAI**. [See what leaves your Mac](Docs/Privacy.md).

![Luma home screen with a local chat composer, Briefing, Work and the browser shortcut](Docs/Luma.png)

## Install

1. [Download Luma.dmg](https://github.com/guangshinhaha/luma/releases/latest/download/Luma.dmg) and open it from Downloads.
2. Drag **Luma** into **Applications**. If upgrading, quit the older copy first and choose **Replace**.
3. Eject the disk image and open **Luma** from Applications.

**Updating to 1.1.1** fixes typing after your first message. You can draft a follow-up while Luma replies, then press Return when it's finished. Copy any unsent drafts before quitting. Saved chats and tasks carry over.

The first response can take a little longer as the model loads. No Terminal, separate model download or subscription is required.

**First launch.** The build is ad-hoc signed and has no Apple notarization. If macOS cannot verify the developer, confirm that you trust the download. After trying to open Luma, go to **System Settings → Privacy & Security**, find Luma under Security and choose **Open Anyway** if available. Follow [Apple’s guidance](https://support.apple.com/en-us/102445). If macOS reports malware or a damaged file, stop and check the download.

<details>
<summary>Optional checksum verification</summary>

Download [Luma.dmg.sha256](https://github.com/guangshinhaha/luma/releases/latest/download/Luma.dmg.sha256) beside the DMG. Run the following in Terminal if both are in Downloads.

```sh
cd ~/Downloads
shasum -a 256 -c Luma.dmg.sha256
```

The expected result is `Luma.dmg: OK`. This verifies file integrity. A checksum alone does not establish publisher identity.

</details>

## Give Luma your first task

| What to try | What happens |
| --- | --- |
| “I’ll check the venue availability tomorrow.” | Luma offers a dated task. Add, edit or dismiss it from the conversation. |
| “Every Monday at 9am, remind me to send the report.” | Review the time and save the alert. You can snooze it, mark it done or request a change by name. |
| “Research Swift programming language documentation.” | Review the query. Luma opens a browser, visits relevant pages and writes a local answer with source cards. |
| “Every weekday at 9am, research Swift releases.” | Review a recurring web task. Find the latest result under **Briefing → Scheduled research**. |
| “Connect my Gmail.” | Pick the items to read and sign in with an approved Google desktop client. For an instant demo, choose **Work → Try sample inbox**. |

## A briefing that follows up

Open **Briefing → Preferences** to choose a daily plan, in-app check-ins, work notifications and meeting alerts. A brief can include overdue tasks, calendar events, three 25-minute focus blocks, suggested follow-ups and new research results. Connect a calendar to avoid busy times.

Luma recognizes phrases such as “I need to” and unchecked list items in your own recent notes and messages. Optional automatic capture adds those commitments as local tasks. It never enables an alert or starts web research on its own. For a task that needs more work, choose the sparkles button and ask for a local draft or a browser run.

![Briefing with upcoming tasks and suggested follow-ups extracted from notes](Docs/Briefing.png)

## Work with your inbox

**Try it without a private account.** Open **Work → Try sample inbox**. Click the message from Maya and choose **Draft reply**. Or ask `/askwork Who requested the launch dates?`. For a live check without signing in, connect the published Google holiday calendar or a public GitHub repository.

| Connection | What you can bring in |
| --- | --- |
| Google Workspace | Gmail previews, Google Calendar, open Google Tasks, Drive file listings |
| Microsoft 365 | Outlook previews and events, Microsoft To Do, OneDrive file listings |
| Apple Mail, Calendar and Reminders | Recent inbox headers, today’s events and open reminders already available on your Mac |
| Published calendars and GitHub | Dated events from published Google or Outlook ICS links and open issues from a public repository |

Connections read a limited set of recent items. Refresh manually or opt in to checks every 15 minutes. Direct Google and Microsoft connections need your own OAuth app registration and may require admin consent. The connectors cannot send mail or edit accounts. Luma can draft a reply locally and open a composer for your review.

[Setup, permission scopes and troubleshooting](Docs/Connections.md)

![Luma Work showing a clearly labeled sample inbox](Docs/Work.png)

## Watch Luma browse

Click the globe or type `/web` followed by a question or a public HTTPS link. The built-in browser can search, read results, follow relevant links on a site and return excerpts with a local summary. Continue another chat while it works. Inspect **View activity**, choose **Take control** or **Stop**, and use **Read page** to add a page after navigating yourself.

- **Schedule research** once, daily, on weekdays or weekly. Try `/schedule Swift language news every Monday at 9am`.
- **Watch a page** for a new phrase, a change in readable text or a visible price below a threshold. Try `/watch https://www.swift.org/` and pick an interval. A price match may refer to an accessory or monthly rate. Verify offers on the site.
- **Review a form** before filling supported empty text fields. A site can see values immediately. You handle logins, final submissions, orders, bookings and payments.

Leave Luma running in the menu bar for new research, work refreshes and page checks. It catches up after sleep or relaunch. Previously scheduled macOS alerts can still arrive when the app is quit. Some sites require human interaction or block automated reading.

## Local AI and optional OpenAI

The included Qwen3 1.7B Q4_K_M model runs through llama.cpp and Metal. It can miss details or invent them. Review sources, dates, ownership and draft language. Use `/local` before a request to force an offline answer.

For a second opinion, save your own API key under **Settings → OpenAI** and choose **Actions → Ask OpenAI** or type `/openai` followed by a question. Review each request before sending it. Public web excerpts are optional. API charges and provider retention terms apply. Luma stores the key in macOS Keychain. [OpenAI setup and privacy](Docs/Privacy.md#optional-openai-key)

## Notes, files and shortcuts

Drop a text PDF, image, RTF or plain text file into chat. Attach up to five sources under 40 MB each. Luma uses up to 12,000 characters divided across them, reads up to 100 PDF pages and uses Vision for image OCR. Scanned PDFs need a text layer. **Files → Organize copies** sorts copies in a folder you select and preserves the originals.

Chats, notes, tasks, file paths, schedules and browser evidence are saved as unencrypted JSON at `~/Library/Application Support/Luma/library.json`. Attached source text stays in memory until removed or Luma quits. Saved conversations may contain excerpts. [Read the data flow and limits](Docs/Privacy.md).

| Shortcut or command | Action |
| --- | --- |
| ⇧⌘Space | Bring Luma forward when the global shortcut is enabled |
| ⌘N / ⌘T / ⇧⌘N | New chat, task or note |
| ⌘K / ⌘O / ⌘, | Search, attach files or open Settings |
| Return / ⇧Return | Send or insert a line break |
| `/today` · `/tasks` · `/reminders` | Plan the day, list tasks or see active reminders and scheduled work |
| `/note` · `/notes` | Save or list notes |
| `/inbox` · `/work` · `/askwork` | List mail, review work or ask about loaded previews locally |

## Build and test

Use an Apple silicon Mac with Swift 5.10 or later, the macOS 14 SDK or newer, Xcode Command Line Tools and CMake.

```sh
git clone https://github.com/guangshinhaha/luma.git
cd luma
Scripts/build.sh
open Luma.app
```

The first build downloads and verifies pinned model and llama.cpp sources. A bare SwiftPM build omits the bundled model, helper and artwork.

| Command | Coverage |
| --- | --- |
| `Scripts/test.sh` | Offline checks for storage, reminders, planning, work, API payloads, browser policy, documents and OCR |
| `Scripts/test.sh --app` | Temporary app window, follow-up typing and focus, keyboard controls, reminders, local document Q&A and cancellation |
| `Scripts/test.sh --work` | Sample inbox, on-device reply drafting and work Q&A without a real account |
| `Scripts/test.sh --connectors` | Public Google calendar and GitHub requests, plus local sign-in callbacks with simulated tokens |
| `Scripts/test.sh --web` | Connector checks, live web search, background research, form fixture, takeover and stop |
| `Scripts/package.sh` | Build a drag-to-install DMG and SHA-256 checksum in `dist/`. Requires Python 3 with venv and pip |

[Design system](DESIGN.md) · [Muse comparison](Docs/Muse.md) · [Model and runtime credits](Assets/ThirdParty.txt) · [Releases](https://github.com/guangshinhaha/luma/releases) · [Report an issue](https://github.com/guangshinhaha/luma/issues)
