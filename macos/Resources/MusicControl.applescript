on run argv
    set commandName to item 1 of argv
    set ownedID to item 2 of argv
    set quietUntil to (item 3 of argv) as integer
    set quietStart to (item 5 of argv) as integer
    set quietEnabled to (item 6 of argv) is "true"
    set transitionLead to (item 4 of argv) as integer
    if commandName is "auto" or commandName is "play" then
        if not my canBeginPlayback(quietStart, quietUntil, quietEnabled, transitionLead) then return "quiet"
    end if
    try
        if commandName is "end" or commandName is "pause" or commandName is "status" then
            if application id "com.apple.Music" is not running then return "closed"
        end if
        with timeout of 6 seconds
            tell application id "com.apple.Music"
                if commandName is "status" then
                    if player state is playing then return "active"
                    return "idle"
                end if
                if commandName is "end" then
                    if player state is not playing then return "idle"
                    if ownedID is "" then return "untouched"
                    if (persistent ID of current track as text) is not ownedID then return "untouched"
                    pause
                    return "paused"
                end if
                if commandName is "pause" then
                    if player state is playing then pause
                    return "paused"
                end if
                if commandName is not "auto" and commandName is not "play" then return "error"
                if player state is playing then return "already"
                try
                    set trackID to persistent ID of current track as text
                    if trackID is "" then return "select"
                on error
                    return "select"
                end try
                if not my canBeginPlayback(quietStart, quietUntil, quietEnabled, transitionLead) then return "quiet"
                play
                repeat 8 times
                    if player state is playing then exit repeat
                    delay 0.12
                end repeat
                if player state is not playing then return "select"
                set playingID to persistent ID of current track as text
                if not my canBeginPlayback(quietStart, quietUntil, quietEnabled, 0) then
                    if playingID is trackID then pause
                    return "quiet"
                end if
                return "started|" & playingID
            end tell
        end timeout
    on error messageText number errorNumber
        if errorNumber is -1743 then return "denied"
        if errorNumber is -1712 then return "timeout"
        if errorNumber is -1728 then return "select"
        return "error"
    end try
end run

on canBeginPlayback(quietStart, quietUntil, quietEnabled, transitionLead)
    set clockTime to time of (current date)
    if not quietEnabled then return true
    if quietStart is quietUntil then return false
    set finishTime to (clockTime + transitionLead) mod 86400
    if quietStart < quietUntil then
        if clockTime >= quietStart and clockTime < quietUntil then return false
        return not (finishTime >= quietStart and finishTime < quietUntil)
    end if
    if clockTime >= quietStart or clockTime < quietUntil then return false
    return not (finishTime >= quietStart or finishTime < quietUntil)
end canBeginPlayback
