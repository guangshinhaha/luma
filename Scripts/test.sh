#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .local
swiftc -parse-as-library -target "$(uname -m)-apple-macosx14.0" Sources/Luma/{Library,Services,Store,Reminders,Planner,Secretary,Briefing,WebPlan,BrowserAgent,PageWatch,RemindersConnection,FormReview,ScheduledResearch,Work,WorkStore,NetworkServices,WorkAuth,WorkAPI,OpenAI,PublishedCalendar}.swift Tests/LumaTests/*.swift -o .local/checks
.local/checks "$@"
if [[ ${1:-} = "--app" || ${1:-} = "--web" || ${1:-} = "--work" ]]; then
    Scripts/build.sh debug
    if [[ "$1" = "--web" ]]; then
        .local/Luma.app/Contents/MacOS/Luma --snapshot --web-check
    elif [[ "$1" = "--work" ]]; then
        .local/Luma.app/Contents/MacOS/Luma --snapshot --work-check
    else
        .local/Luma.app/Contents/MacOS/Luma --snapshot
    fi
fi
