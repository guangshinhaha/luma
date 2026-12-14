# Privacy in Luma 1.1

**Local by default.** The DMG includes Qwen3 1.7B and a llama.cpp inference helper. Ordinary questions, file analysis, task suggestions, work Q&A and browser summaries use that model on your Mac. Luma does not require an account, send analytics or fall back to a hosted model automatically.

**New in 1.1.** Web tasks, account connections and optional OpenAI requests can use the internet. Turn on **Settings → Pause web, connectors and OpenAI** to stop Luma’s active browser and cloud requests, prevent connector refreshes and pause future web checks. Existing schedules resume when this switch is turned off. A missed schedule can run then. Stopping cannot recall requests a service has already received. This switch does not change how macOS or other apps sync their data.

## What leaves the Mac

| Action | Destination and data |
| --- | --- |
| Search online | DuckDuckGo receives the current search query. Brave Search may receive it if the first provider returns no usable results. Luma opens selected result pages. |
| Browse a link | The supplied websites and resources they load receive browser requests, including your IP address and ordinary browser metadata. Direct links can lead to other pages through redirects and same-site navigation. |
| Schedule research or watch a page | The approved query or URL goes online on each run. Page text is checked locally for changes, phrases or visible prices. The condition itself stays local. |
| Fill a form | The website can read values as soon as Luma fills them or you type them. The review action fills selected text fields. You decide whether to submit on the site. |
| Connect a service | The provider receives authorization and the relevant API requests. GitHub receives the public repository name. A calendar publisher receives a request for the selected calendar link. See [work connections](Connections.md). |
| Ask OpenAI | The selected model, reviewed question and any explicitly selected public web excerpts go directly to the OpenAI Responses API using your key. Luma sends no account list, tools, files, custom instructions or prior chat history with that request. |
| Open a draft, account link or local file | The chosen email application, browser or Finder handles that action. Those applications have their own privacy settings. |

## Browser controls

- A blue globe marks a web request. By default Luma shows the search query or destination list before starting. You can skip future chat reviews from that sheet and restore them in **Briefing → Preferences**. Explicit task delegation and schedule editors have their own start controls.
- Use `/local` before a request to keep it in the local model. The browser does not receive attached documents or the rest of your conversation. Keep private URLs, credentials and sensitive information out of the current request.
- Browsing uses a separate, nonpersistent WebKit data store. It does not inherit your Safari or Chrome login. Cookies can remain available within a session. Close the browser with **×** to discard the session. Hiding the panel leaves the session open.
- Luma uses a fixed navigation and text extraction routine. It checks HTTPS destinations, skips literal IP addresses and common local hostnames, filters links, and limits automatic navigations to GET and HEAD. These checks are not a network sandbox. Sites run their own JavaScript and can make their own requests.
- **Take control** ends automated browsing. **Read page** adds visible text to local evidence. Use it only on public content. Luma does not need your passwords or payment details. A site can block automated reading or require manual interaction.
- Scheduled research and page checks run only while Luma is open, including in the menu bar. They use separate browser sessions. No server continues the work while your Mac is asleep or the app is quit.

## Optional OpenAI key

1. Open **Settings → OpenAI**, paste your personal API key into the secure field and choose **Save key**. Saving does not send a test request.
2. In chat, use **Actions → Ask OpenAI** or `/openai Write a short agenda`. To compare an eligible answer, choose its cloud icon. Review the text, optionally select the displayed public web excerpts and choose **Send to OpenAI**.
3. Cloud answers carry a model label. API usage can incur charges to your OpenAI account. The default choice is [GPT-5.4 mini](https://developers.openai.com/api/docs/models/gpt-5.4-mini). Availability depends on your project.
4. Use **Settings → OpenAI → Remove** to delete the local key. To revoke it, manage it in [your OpenAI project](https://platform.openai.com/api-keys).

Luma calls the [Responses API](https://developers.openai.com/api/reference/resources/responses/methods/create) with `store=false`. OpenAI may retain data for purposes including abuse monitoring under its [API data controls](https://developers.openai.com/api/docs/guides/your-data). Follow your workplace’s data policy. The app cannot identify every secret that a user pastes into a question.

## What stays on the Mac

- The unencrypted file `~/Library/Application Support/Luma/library.json` stores chats, settings, notes, tasks, recent file paths, connected source settings, schedules, watch conditions, activity URLs and excerpts used in browser answers. It can contain private messages, document excerpts, event titles and provider information. The app restricts the file to the local user. Backups may also contain it.
- Account tokens, the Google desktop credential, custom calendar feed URLs and an optional OpenAI API key use the Mac’s Keychain. Luma does not sync these Keychain entries. Model selection, shortcut settings and a key-present flag use app preferences. The original OAuth JSON file stays wherever you downloaded it.
- Work listings and attached source text are held in memory. Saved chats, briefs, task titles, drafts and selected excerpts can retain information from them. Disconnecting a service clears its loaded item list and removes its stored credential. A work preview already attached to a chat can remain in memory until detached or the app quits.
- macOS notifications can show task and meeting titles or watch conditions. Work refresh notifications contain a count. Change preview behavior in System Settings if others can see your screen.
- Turn off schedules, watches, daily notifications and task alerts before deleting local data. Disconnect providers and remove the optional OpenAI key separately. Deleting a chat does not remove separate notes or tasks created from it.

## Verification boundaries

The 1.1 test suite covers the local model, sample work inbox, browser takeover, cancellation, reviewed form fields, local sign-in callbacks and synthetic API responses. Live checks use public sites, a published Google calendar and public GitHub issues. Live private mailbox sign-in, tenant consent rules, system permission prompts, notification delivery and paid OpenAI inference require validation in your own environment. Luma 1.1 is ad-hoc signed and has no Apple notarization or enterprise deployment certification.
