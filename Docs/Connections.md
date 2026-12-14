# Connecting work accounts

Luma 1.1 brings recent items from several sources into **Work** on your Mac. Select a connection and review the data it will read. Direct Google and Microsoft sign-in requires an OAuth app registration you control or one your organization provides. The public download contains no shared credentials.

![Work connections on a Mac](Connections.png)

## Try it without a work account

| If you want to try | Open **Work** and choose |
| --- | --- |
| A local inbox | **Try sample inbox**. Select the request from Maya, enter “Ask for both dates before I decide” and choose **Draft reply**. No network connection is required. Sample items carry a label and stay out of your personal agenda. |
| A live calendar | **Published calendar → Connect → US holidays · Google**. The app reads Google's [public holiday feed](https://calendar.google.com/calendar/ical/en.usa%23holiday%40group.v.calendar.google.com/public/basic.ics). |
| Live project updates | **GitHub → Connect**. Use `swiftlang/swift` or another public `owner/repository`. Luma reads up to 12 issues from the 30 most recently updated open items, excluding pull requests. No GitHub token is requested. |

After connecting your first source, use the **Connections** tab to add another. Select **Refresh** in the inbox to reload items. Automatic refresh is optional and runs every 15 minutes while Luma is running. Manual connections start empty after relaunch until you refresh them.

### Work with the loaded items

- **Brief me** or `/work` lists items that may need attention. `/inbox` lists recent mail. `/work launch` searches your loaded items for “launch”.
- **Ask about work** or `/askwork Who requested the launch dates?` selects up to five matching previews for an on-device answer. Luma uses the highest-priority items if there is no keyword match. It excludes sample items when real data is available. Review the source chips before relying on an answer.
- Click an item to see its preview, make a local task, open a supported link in your default browser or ask for a draft. File items contain names and timestamps. To discuss file contents, attach the document in a local chat.
- **Briefing** can suggest follow-ups from unread requests and open tasks. Work suggestions require review even when automatic capture is enabled for your own messages and notes. Calendar events inform daily plans and optional meeting alerts.
- **Draft reply** creates text on the Mac. With a direction, Luma uses the sender, subject and your direction. Without one, it uses request text from the preview. The envelope button hands text to the system mail composer. Check the wording, recipients and thread before sending. Luma does not send through Gmail or Graph.

![Sample work inbox](Work.png)

![Local reply drafted from an example direction](Reply.png)

## Use accounts already on the Mac

**Apple Mail** works with the combined inbox in the Mail app, including Gmail and Exchange accounts added there. Choose **Work → Apple Mail → Connect**. macOS may ask to allow Luma to control Mail. This permission is broad. Luma uses a fixed read-only script for the identifier, subject, sender, time and read status of up to 12 messages. It does not read the body. Mail may open during a refresh. To revoke access, use **System Settings → Privacy & Security → Automation**.

For calendar accounts synced with the Mac, open **Settings → Apple Calendar → Connect**. For tasks, go to **Briefing → Preferences → Suggest open tasks from Apple Reminders**. macOS requests full calendar or reminders access. Luma uses read operations. Added reminders become independent tasks in Luma.

## Google Workspace and Gmail

1. Use a [Google Cloud project](https://console.cloud.google.com/) approved for the accounts you want to test. Enable the Gmail, Google Calendar, Google Tasks and Google Drive APIs for the sources you intend to use.
2. Set up the OAuth consent screen in Google Auth Platform. Add the relevant scopes under Data Access. For an external app in testing, add the permitted test accounts.
3. Create a **Desktop app** OAuth client and download its JSON. See Google’s [credential guide](https://developers.google.com/workspace/guides/create-credentials) and [desktop sign-in flow](https://developers.google.com/identity/protocols/oauth2/native-app).
4. In Luma, choose **Work → Google Workspace → Connect**, or type `Connect my Gmail`. Check only the sources you want. Select **Import client JSON** and choose the downloaded file, or enter the desktop client ID and secret. Do not share this file or commit it to a repository.
5. Choose **Sign in**. Complete consent in the default browser and return to Luma. The app listens briefly on the IPv4 loopback interface for the response.

| Source | Google OAuth scope suffix | Luma reads per refresh |
| --- | --- | --- |
| Gmail | `gmail.readonly` | Up to 10 inbox messages, including headers, read status, timestamps and snippets |
| Calendar | `calendar.events.readonly` | Up to 50 events on the primary calendar over seven days starting today |
| Tasks | `tasks.readonly` | Up to 30 open tasks from the default list |
| Drive | `drive.metadata.readonly` | Up to 15 recently modified names, modification dates and links |

The full scopes start with `https://www.googleapis.com/auth/`. Some scopes allow more reading than the fields shown above. Google may require verification or organization approval, especially for [restricted scopes](https://developers.google.com/identity/protocols/oauth2/production-readiness/restricted-scope-verification). A personal test registration does not confer approval for deployment across an organization. Gmail links open the first browser account. Switch to the connected account if a link does not resolve.

## Microsoft 365 and Outlook

1. In the [Microsoft Entra admin center](https://entra.microsoft.com/), follow Microsoft’s [app registration guide](https://learn.microsoft.com/en-us/entra/identity-platform/quickstart-register-app). Select an account type allowed by your organization.
2. In **Authentication**, add **Mobile and desktop applications** with the redirect URI `http://localhost`. Luma chooses a temporary port following Microsoft’s [loopback rules](https://learn.microsoft.com/en-us/entra/identity-platform/reply-url#localhost-exceptions). This is a public desktop client. There is no client secret field.
3. Under **API permissions**, select **Microsoft Graph → Delegated permissions** and configure only the sources you need. Obtain admin consent if required.
4. In Luma, choose **Work → Microsoft 365 → Connect** or type `Connect my Outlook`. Paste the Application (client) ID. For a single-tenant registration, enter the Directory (tenant) ID. Other choices are `common`, `organizations` and `consumers` subject to the registration’s supported account types.
5. Choose **Sign in** and review the requested permissions in your browser.

| Source | Graph delegated permission | Luma reads per refresh |
| --- | --- | --- |
| Outlook inbox | `Mail.Read` | Up to 12 subjects, senders, message previews, dates, read status and links |
| Outlook calendar | `Calendars.ReadBasic` | Up to 50 events in the default calendar over seven days starting today |
| Microsoft To Do | `Tasks.Read` | Up to 30 tasks from each of up to three lists, with completed items filtered out |
| OneDrive | `Files.Read` | Up to 20 root items, with folders filtered out. Only file metadata is displayed |

Luma requests `offline_access` to refresh authorization and uses [authorization code flow with PKCE](https://learn.microsoft.com/en-us/entra/identity-platform/v2-oauth2-auth-code-flow). The Microsoft endpoints target the public Microsoft cloud. Sovereign clouds, custom enterprise endpoints and tenant-specific controls have not been tested. See Microsoft’s [permission descriptions](https://learn.microsoft.com/en-us/graph/permissions-reference).

## Published calendars

For a calendar already approved for public sharing, use its published HTTPS link. Luma accepts [Google’s public iCal address](https://support.google.com/calendar/answer/37083?hl=en) or an [Outlook published ICS link](https://support.microsoft.com/en-us/outlook/share-your-calendar-in-outlook-on-the-web). Avoid publishing a private work calendar to test Luma. Direct account sign-in or Apple Calendar works for private events.

Custom calendar URLs are kept in Keychain. The reader imports up to 80 dated events over the next 90 days. It skips cancelled events and recurring rules, and supports UTC, system local time, IANA time zones and a limited set of Windows zone names. Use an account connection for expanded recurring series.

## Disconnect and troubleshoot

Each provider supports one connection. Choose **Work → Connections → Connected → Disconnect** before changing the account or requested scopes. Disconnecting removes local authorization material and the in-memory list. It leaves saved tasks, notes, answers and briefings in your library. Revoke grants separately in your provider’s account settings or through your administrator.

- **Access denied** usually means a service is disabled, consent is missing, or the organization disallows the app. Review the named source under **Connections**.
- **No results** can reflect an empty inbox, scope restrictions or a limited result window. Refresh manually. Luma does not index full account histories.
- **Sign-in timed out** means the desktop app did not receive an accepted callback within four minutes. Check the desktop client type and redirect URI. Complete authorization in the browser on the same Mac. Do not paste tokens or callback URLs into chat.
- **Pause web, connectors and OpenAI** in Settings stops Luma’s browser and online requests and pauses refresh. Existing work previews stay available in memory. Apple Calendar and Reminders use the system stores on the Mac, which macOS may sync independently.

See [Privacy and data flow](Privacy.md) for local storage, optional cloud requests and test coverage.
