#Requires AutoHotkey v2.0
#SingleInstance Ignore
#NoTrayIcon

cfg := A_AppData "\UR02"
request := cfg "\UR02-capture.request"
token := FormatTime(A_NowUTC, "yyyyMMddHHmmss") "-" A_TickCount
session := ProcessExist() " " token
appTrace := cfg "\UR02-capture-" ProcessExist() "-" token ".log"
reportName := "UR02-report-" FormatTime(, "yyyy-MM-dd_HH-mm-ss") "-" ProcessExist() ".txt"
events := []
lastSnapshot := ""

mutex := DllCall("CreateMutexW", "Ptr", 0, "Int", 0, "Str", "Local\UR02-Log-Collector", "Ptr")
mutexError := A_LastError
if !mutex || mutexError = 183 {
    MsgBox("Сборщик UR02WIN уже запущен или Windows не даёт начать запись.", "UR02WIN", "Icon!")
    ExitApp(1)
}

try {
    DirCreate(cfg)
    report := OpenReport()
    OnExit(CleanUp)
    requestFile := FileOpen(request, "w", "UTF-8-RAW")
    requestFile.Write(session)
    requestFile.Close()
} catch as err {
    MsgBox("Не удалось начать запись.`n`n" err.Message, "UR02WIN", "Icon!")
    ExitApp(1)
}

callback := CallbackCreate(WindowEvent, "Fast", 7)
foregroundHook := DllCall("SetWinEventHook", "UInt", 3, "UInt", 3, "Ptr", 0,
    "Ptr", callback, "UInt", 0, "UInt", 0, "UInt", 0, "Ptr")
focusHook := DllCall("SetWinEventHook", "UInt", 0x8005, "UInt", 0x8005, "Ptr", 0,
    "Ptr", callback, "UInt", 0, "UInt", 0, "UInt", 0, "Ptr")
Queue(Format("started Windows={} focus hook={} foreground hook={}", A_OSVersion, !!focusHook, !!foregroundHook))
TakeSnapshot()
SetTimer(TakeSnapshot, 50)
SetTimer(FlushEvents, 250)

ui := Gui(, "Сборщик логов UR02WIN")
ui.SetFont("s10", "Segoe UI")
ui.AddText("w440", "Воспроизведи сбой в Kodi или в трее. Затем вернись в это окно и сохрани отчёт.")
status := ui.AddText("w440", "Запись Windows идёт. Ожидаю журнал UR02WIN…")
save := ui.AddButton("xm w200 Default", "Сохранить отчёт")
save.OnEvent("Click", SaveReport)
ui.OnEvent("Close", SaveReport)
ui.OnEvent("Escape", SaveReport)
SetTimer(CheckStatus, 250)
ui.Show()
return

OpenReport() {
    global reportPath
    for folder in [A_Desktop, A_Temp] {
        reportPath := folder "\" reportName
        try {
            out := FileOpen(reportPath, "w", "UTF-8")
            out.Write("UR02WIN diagnostic report | UTC | tick = Windows monotonic milliseconds`r`n")
            out.Write("=== Windows focus events ===`r`n")
            return out
        }
    }
    throw Error("Нет доступа к рабочему столу и временной папке.")
}

Queue(message) {
    events.Push(FormatTime(A_NowUTC, "yyyy-MM-dd'T'HH:mm:ss") "." A_MSec "Z tick=" (A_TickCount & 0xFFFFFFFF)
        " " message "`r`n")
}

WindowEvent(_, event, hwnd, objectID, childID, thread, eventTick) {
    events.Push(Format("event={} eventTick={} hwnd={:X} object={} child={} thread={}`r`n",
        event = 3 ? "foreground" : "focus", eventTick & 0xFFFFFFFF, hwnd,
        objectID << 32 >> 32, childID << 32 >> 32, thread))
}

TakeSnapshot() {
    global lastSnapshot
    info := Buffer(24 + 6 * A_PtrSize, 0)
    NumPut("UInt", info.Size, info)
    ok := DllCall("GetGUIThreadInfo", "UInt", 0, "Ptr", info)
    foreground := DllCall("GetForegroundWindow", "Ptr")
    focus := ok ? NumGet(info, 8 + A_PtrSize, "Ptr") : 0
    menu := ok ? NumGet(info, 8 + 3 * A_PtrSize, "Ptr") : 0
    flags := ok ? NumGet(info, 4, "UInt") : 0
    key := Format("{:X}/{:X}/{:X}/{:X}", foreground, focus, menu, flags)
    if key = lastSnapshot
        return
    lastSnapshot := key
    Queue(Format("snapshot fg={} focus={} menu={} flags=0x{:X}",
        DescribeWindow(foreground), DescribeWindow(focus), DescribeWindow(menu), flags))
}

DescribeWindow(hwnd) {
    if !hwnd
        return "-"
    proc := "?", cls := "?"
    try proc := WinGetProcessName(hwnd)
    try cls := WinGetClass(hwnd)
    return Format("{:X}/{}/{}", hwnd, proc, cls)
}

FlushEvents() {
    global events
    Critical("On")
    batch := events
    events := []
    Critical("Off")
    try {
        for line in batch
            report.Write(line)
    } catch as err {
        SetTimer(FlushEvents, 0)
        MsgBox("Сбой записи отчёта.`n`n" err.Message, "UR02WIN", "Icon!")
        ExitApp(1)
    }
}

CheckStatus() {
    if FileExist(appTrace) {
        status.Text := "Запись идёт. UR02WIN подтвердил начало журнала."
        SetTimer(CheckStatus, 0)
    }
}

SaveReport(*) {
    if !save.Enabled
        return
    save.Enabled := false
    status.Text := "Сохраняю отчёт…"
    StopRequest()
    SetTimer(FinishReport, -850)
}

FinishReport() {
    SetTimer(TakeSnapshot, 0)
    SetTimer(FlushEvents, 0)
    StopHooks()
    Queue("recording stopped")
    FlushEvents()
    try {
        report.Write("`r`n=== UR02WIN session ===`r`n")
        if FileExist(appTrace) {
            report.Write(FileRead(appTrace, "UTF-8"))
            report.Close()
            try FileDelete(appTrace)
        } else {
            report.Write("UR02WIN did not create a session log. Windows events were recorded. Start UR02WIN and repeat the capture.`r`n")
            report.Close()
        }
    } catch as err {
        MsgBox("Не удалось дописать журнал UR02WIN.`n" reportPath "`n`n" err.Message, "UR02WIN", "Icon!")
        ExitApp(1)
    }
    MsgBox("Отчёт сохранён. Пришли этот файл в чат.`n`n" reportPath, "UR02WIN")
    ExitApp()
}

StopRequest() {
    try {
        if FileRead(request, "UTF-8") = session
            FileDelete(request)
    }
}

StopHooks() {
    global foregroundHook, focusHook, callback
    if IsSet(foregroundHook) && foregroundHook {
        DllCall("UnhookWinEvent", "Ptr", foregroundHook)
        foregroundHook := 0
    }
    if IsSet(focusHook) && focusHook {
        DllCall("UnhookWinEvent", "Ptr", focusHook)
        focusHook := 0
    }
    if IsSet(callback) && callback {
        CallbackFree(callback)
        callback := 0
    }
}

CleanUp(*) {
    StopRequest()
    StopHooks()
    DllCall("CloseHandle", "Ptr", mutex)
}
