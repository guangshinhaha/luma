<p align="center">
  <img src="Docs/Icon.png" width="104" height="104" alt="">
</p>

<h1 align="center">Luma</h1>

<p align="center"><strong>A personal AI assistant that runs on your Mac.</strong><br>
Plan your day, ask questions about a PDF, and turn ideas into notes and tasks.<br>
No account, API key, or internet connection needed for chat.</p>

<p align="center">
  <a href="https://github.com/guangshinhaha/luma/releases/latest/download/Luma.dmg"><strong>⬇ Download Luma for Mac (.dmg)</strong></a>
  &nbsp; · &nbsp; <a href="#install">Installation</a>
  &nbsp; · &nbsp; <a href="https://github.com/guangshinhaha/luma/releases/latest">Release notes</a>
</p>
<p align="center">Apple silicon (M1 or newer) · macOS 14 Sonoma or later · About 1.1 GB, model included</p>

![Luma home screen with shortcuts to plan your day, summarize a file, and take a note](Docs/Luma.png)

## Install

1. **[Download Luma.dmg](https://github.com/guangshinhaha/luma/releases/latest/download/Luma.dmg)** and open it from Downloads.
2. Drag **Luma** onto **Applications** in the installer window.
3. Eject the Luma disk image. Open **Finder → Applications → Luma**.

The first AI response can take a little longer while your Mac prepares the model. No separate model download or Terminal commands are needed.

> **First launch on macOS**<br>
> This build is ad-hoc signed and has not been notarized by Apple. If macOS cannot verify the developer, first confirm that you downloaded it from this repository and trust the build. After attempting to open Luma, go to **System Settings → Privacy & Security**, find Luma under Security, and choose **Open Anyway** if available. Follow [Apple’s instructions](https://support.apple.com/en-us/102445). If macOS reports malware or a damaged app, stop and check the download.

<details>
<summary>Optional download verification</summary>

Download the [SHA-256 checksum](https://github.com/guangshinhaha/luma/releases/latest/download/Luma.dmg.sha256) next to the DMG. From Terminal, run the following if both files are in Downloads.

```sh
cd ~/Downloads
shasum -a 256 -c Luma.dmg.sha256
```

The expected result is `Luma.dmg: OK`. A checksum verifies that the file matches the release. It does not verify the publisher’s identity.

</details>

## What can Luma do?

| Feature | Try it |
| --- | --- |
| **Chat offline** | Brainstorm, rewrite a paragraph, or draft a reply. Click the envelope under an answer to review a draft in your email app. You decide when to send. |
| **Work with documents** | Drop a PDF, text file, RTF, or image into chat. Ask for a summary, action items, or a specific detail. Follow up while the source stays attached. |
| **Plan around meetings** | Choose **Plan my day** for up to three 25-minute focus blocks based on open tasks. Connect Apple Calendar to avoid busy timed meetings. |
| **Capture tasks** | Type `/task Call Jo tomorrow at 9am`. Review the time and save the alert to enable a notification. A due date on its own does not trigger an alert. |
| **Keep notes** | Type `/note Launch ideas`, or save an answer with the note button. Attach a note to a later chat using **+**. |
| **Organize files** | Add files in **Files → Add files** and choose **Organize copies**. Review the categories and choose a destination. Luma sorts copies into a new folder and leaves the originals in place. |
| **Find past work** | Press **⌘K** to search conversations, notes, tasks, and filenames. Right-click a chat to pin, rename, export as Markdown, or delete it. |

## Make it yours

Click your name in the sidebar to set your display name, add custom instructions, connect Calendar, or enable the global shortcut. The sun in the menu bar gives you quick access to tasks and notes while the main window is closed.

| Shortcut | Action |
| --- | --- |
| ⇧⌘Space | Bring Luma forward from another app when enabled |
| ⌘N | Start a chat |
| ⌘O | Attach files |
| ⌘T | Create a task |
| ⇧⌘N | Create a note |
| ⌘K | Search Luma |
| ⌘, | Open Settings |
| Return / ⇧Return | Send / insert a new line |

Use `/today`, `/tasks`, `/notes`, or `/help` in the composer for quick actions.

## Privacy and limits

- **Local inference.** Luma runs Qwen3 1.7B Q4_K_M via llama.cpp and Metal on your Mac. The language model has no browser, inbox, Messages access, or ability to execute commands. Check important details in its answers.
- **Local storage.** Chats, tasks, notes, settings, and recent file paths are saved as unencrypted JSON in `~/Library/Application Support/Luma/library.json`. Messages may contain document excerpts and calendar details. Deleting a chat leaves separately saved notes and tasks intact.
- **Selected sources.** Attachments stay in memory for that conversation until removed or Luma quits. Reattach after restarting. Luma reads up to five sources under 40 MB each and uses the first 12,000 characters divided across them. Text PDF extraction covers up to 100 pages. Image OCR reads visible text. Scanned PDFs need a text layer.
- **Optional integrations.** Calendar access is used to read events for your daily plan. Notifications require permission. Opening a draft hands its text to your configured email app.

## Build from source

For development, use an Apple silicon Mac with Swift 5.10 or later, the macOS 14 SDK or newer, Xcode Command Line Tools, and CMake.

```sh
git clone https://github.com/guangshinhaha/luma.git
cd luma
Scripts/build.sh
open Luma.app
```

The first build downloads and verifies the pinned model and llama.cpp sources. A bare SwiftPM build omits the bundled model, helper, and artwork.

| Command | Result |
| --- | --- |
| `Scripts/test.sh` | Run local checks for storage, tasks, planning, documents, and OCR |
| `Scripts/test.sh --app` | Also open a temporary test window to exercise keyboard input, file Q&A, and cancellation |
| `Scripts/package.sh` | Build the app, drag-to-install DMG, and SHA-256 file in `dist/`. Requires Python 3 with venv and pip |

[Design system](DESIGN.md) · [Model and runtime credits](Assets/ThirdParty.txt) · [Report an issue](https://github.com/guangshinhaha/luma/issues)
