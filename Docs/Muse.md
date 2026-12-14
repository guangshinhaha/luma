# What Luma learned from Muse

Luma is an independent Mac app. This comparison uses public documentation and does not imply affiliation with Meta. Its main design goal is to let someone hand over a job, keep working, and see what happened when they return.

| Workflow | What the reference describes | What you can do in Luma 1.1 |
| --- | --- | --- |
| Proactive follow-up | [Muse’s overview](https://ai.meta.com/muse/) describes help based on ongoing goals and context. | Review a home check-in and Briefing. Luma detects English commitments, checklist items and some unread requests. Only your own notes and chat messages qualify for opt-in automatic capture. |
| Reminders and repeated work | [Scheduled tasks](https://www.meta.com/help/superintelligence/1484325780075655/) covers natural language, updates and repeated tasks. | Add reminders, review their exact time, request changes by name, snooze, or schedule recurring public research. Luma supports daily, weekday and weekly patterns. It has no location triggers. |
| Browser handoff | [Muse browsing](https://www.meta.com/en-gb/help/superintelligence/2124746764949121/) describes a shared view, interruption, approvals, forms and monitoring. | Watch an embedded WebKit session, take over, read the current page, review supported form fields, stop, inspect sources or watch a public page. You handle sign-in, submission, payment and booking. Luma has no Chrome extension or shared login session. |
| Work connections | [Muse Connectors](https://www.meta.com/en-gb/help/superintelligence/1687253048996149/) describes service-specific permissions, new mail and calendar updates. | Connect selected Google Workspace and Microsoft 365 sources, or use system apps, published calendars and public GitHub issues. Luma reads bounded lists on demand or every 15 minutes. It creates local drafts and tasks. No connector writes to an account. |
| Desktop context | [Muse for Mac](https://www.meta.com/help/superintelligence/1126304576638594/) describes reading files and working across Mac apps. | Attach documents and images, sort copies, and optionally grant access to Calendar, Reminders or Mail. Luma has no need for Full Disk Access. It does not scan Messages or Apple Notes. |
| Concurrent work | [Getting started](https://www.meta.com/help/superintelligence/1331373868832401/) describes working across conversations. | Run a local chat in a second conversation while a web task runs. One browser job and one local or optional cloud response can run concurrently. Inspect the live job from the sidebar. |

## Boundaries worth knowing

The browser uses specific search, link-ranking and visible-text routines. It can follow relevant links and prepare a reviewed form. It cannot drive every website, solve access challenges or finish arbitrary transactions. It shows sources so the person using the app can verify results.

The menu bar keeps Luma available when its main window closes. macOS can deliver previously scheduled notifications independently. New briefs, web checks, calendar refreshes and research require the app to run. Scheduled research catches up once when Luma returns. There is no hosted background worker.

The bundled model is small. Use it for drafting and extracting context, check important claims against the source, and verify deadlines and ownership in replies. [Optional OpenAI requests](Privacy.md#optional-openai-key) are reviewed separately.
