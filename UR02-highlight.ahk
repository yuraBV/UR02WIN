#Requires AutoHotkey v2.0
#SingleInstance Force
#NoTrayIcon
Persistent

; =====================================================================
;  UR02WIN — focus frame around the focused desktop icon
;  Solid, rounded corners — like the focus of the Windows 11 taskbar and tray.
;  Started automatically by UR02.ahk (same folder), which passes its PID as the first argument.
;  Not meant to be started by hand — start UR02.ahk.
; =====================================================================

if A_Args.Length < 8 {
    MsgBox("This file is a part of UR02WIN and is started by UR02.ahk.`nStart UR02.ahk instead.`n`n"
        . "Этот файл — часть UR02WIN, его запускает UR02.ahk.`nЗапускайте UR02.ahk.", "UR02WIN", "Iconi T15")
    ExitApp()
}

; ------------------------------ TUNABLES ------------------------------
COLOR_OUTER   := "FFFFFF"   ; main line
COLOR_INNER   := "1A1A1A"   ; thin inner line — contrast on light wallpapers ("" — none)
THICK         := 3          ; main line thickness, px
THICK_INNER   := 1          ; inner line thickness, px
RADIUS        := 8          ; corner radius, px
PAD           := 2          ; gap between the item and the frame, px
POLL_MS       := 100        ; how often the focus is checked, ms
MAX_SCREEN    := 0.8        ; items larger than 80% of the screen (whole window, video) get no frame
EXCLUDE_EXE   := ["kodi.exe"]   ; no frame in these programs
ONLY_DESKTOP  := true       ; frame on the desktop only (taskbar, tray and Start have their own highlight)

; -------------------------------- STATE --------------------------------
OnError((*) => 1)           ; no modal error boxes: they would take the focus away from the remote
DllCall("SetThreadDpiAwarenessContext", "Ptr", -4, "Ptr")   ; exact pixels on any DPI
ParentPid := Integer(A_Args[1])
ParentWindow := Integer(A_Args[2])

Paused  := false            ; true in mouse mode
Visible := false
UIA := ""
try UIA := ComObject("{ff48dba4-60ef-4201-aa87-54103eef594e}", "{30cbe57d-d9d0-452a-ab13-7ac5ac4825ee}")

Outer := MakeRing(COLOR_OUTER, "UR02-Highlight")              ; UR02.ahk sends the mouse-mode signal to this title
Inner := COLOR_INNER != "" ? MakeRing(COLOR_INNER, "UR02-Highlight-inner") : ""

OnMessage(0x8055, OnMouseMode)      ; from UR02.ahk: wParam 1 = mouse mode, 0 = normal
SetTimer(Track, POLL_MS)
SetTimer(CheckParent, 3000)
StartTray()
return

; =====================================================================

; AutoHotkey stops timers while its own native menu is open. Host the tray menu
; here so the main script can still read and translate the remote's buttons.
StartTray() {
    A_IconTip := A_Args[4]
    if FileExist(icon := A_ScriptDir "\ur02.ico")
        TraySetIcon(icon)
    A_TrayMenu.Insert("1&", A_Args[5], PostTrayCommand.Bind(1))
    A_TrayMenu.Insert("2&")
    A_TrayMenu.Default := A_Args[5]
    A_TrayMenu.Add()
    A_TrayMenu.Add(A_Args[6], PostTrayCommand.Bind(10))
    A_TrayMenu.Add(A_Args[7], PostTrayCommand.Bind(2))
    A_TrayMenu.Add(A_Args[8], PostTrayCommand.Bind(3))
    SetTrayChecks(Integer(A_Args[3]), ParentWindow, 0, A_ScriptHwnd)
    for label, action in Map("&Open", 5, "&Reload Script", 6, "&Edit Script", 7,
            "&Suspend Hotkeys", 8, "&Pause Script", 9, "E&xit", 4)
        A_TrayMenu.Add(label, PostTrayCommand.Bind(action))
    OnMessage(0x8057, SetTrayChecks)
    OnMessage(0x004A, ReceiveParentData)
    A_IconHidden := false
    PostTrayCommand(0)
}

PostTrayCommand(action, *) {
    DllCall("PostMessageW", "Ptr", ParentWindow, "UInt", 0x8056, "Ptr", action, "Ptr", A_ScriptHwnd)
}

SetTrayChecks(flags, sender, _, hwnd) {
    if hwnd != A_ScriptHwnd || sender != ParentWindow
        return
    if flags & 1
        A_TrayMenu.Check(A_Args[7])
    else
        A_TrayMenu.Uncheck(A_Args[7])
    if flags & 2
        A_TrayMenu.Check(A_Args[6])
    else
        A_TrayMenu.Uncheck(A_Args[6])
}

ReceiveParentData(sender, data, _, hwnd) {
    if hwnd != A_ScriptHwnd || sender != ParentWindow || !data
        return
    payload := NumGet(data, 2 * A_PtrSize, "Ptr")
    size := NumGet(data, A_PtrSize, "UInt")
    switch NumGet(data, "UPtr") {
        case 1:
            if !payload || size < 2 || Mod(size, 2)
                return 0
            TrayTip(StrGet(payload, (size // 2) - 1, "UTF-16"), "UR02WIN")
            return 1
    }
    return 0
}

; Ring window: topmost, never activated, click-through, opaque
MakeRing(color, title) {
    g := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale +E0x08000020", title)
    g.BackColor := color
    g.Show("Hide x0 y0 w10 h10")
    WinSetTransparent(255, g.Hwnd)   ; a layered window is needed for click-through
    return g
}

Track() {
    if Paused || !IsObject(UIA) || Excluded() || (ONLY_DESKTOP && !OnDesktop()) {
        HideFrame()
        return
    }
    try r := FocusRect()
    catch
        r := 0
    if !r {
        HideFrame()
        return
    }
    w := r.r - r.l, h := r.b - r.t
    if w * h > MAX_SCREEN * ScreenW() * ScreenH() {
        HideFrame()
        return
    }
    ShowFrame(r.l - PAD - THICK, r.t - PAD - THICK, w + 2 * (PAD + THICK), h + 2 * (PAD + THICK))
}

; Bounding rectangle of the focused element via UI Automation
FocusRect() {
    pEl := 0
    ComCall(8, UIA, "Ptr*", &pEl)              ; IUIAutomation::GetFocusedElement
    if !pEl
        return 0
    rect := Buffer(16, 0)
    try ComCall(43, pEl, "Ptr", rect)          ; IUIAutomationElement::get_CurrentBoundingRectangle
    finally ObjRelease(pEl)
    l := NumGet(rect, 0, "Int"), t := NumGet(rect, 4, "Int")
    r := NumGet(rect, 8, "Int"), b := NumGet(rect, 12, "Int")
    if r - l < 2 || b - t < 2
        return 0
    return {l: l, t: t, r: r, b: b}
}

ShowFrame(x, y, w, h) {
    global Visible
    static last := ""
    key := x "," y "," w "," h
    if key != last {
        PlaceRing(Outer.Hwnd, x, y, w, h, THICK, RADIUS)
        if IsObject(Inner)
            PlaceRing(Inner.Hwnd, x + THICK, y + THICK, w - 2 * THICK, h - 2 * THICK, THICK_INNER, Max(RADIUS - THICK, 1))
        last := key
    }
    if !Visible {
        DllCall("ShowWindow", "Ptr", Outer.Hwnd, "Int", 4)   ; SW_SHOWNOACTIVATE
        if IsObject(Inner)
            DllCall("ShowWindow", "Ptr", Inner.Hwnd, "Int", 4)
        Visible := true
    }
}

; Move the window and cut a rounded ring of thickness t out of it
PlaceRing(hwnd, x, y, w, h, t, rad) {
    WinMove(x, y, w, h, hwnd)
    d := 2 * rad, di := Max(2 * (rad - t), 0)
    outerRgn := DllCall("gdi32\CreateRoundRectRgn", "Int", 0, "Int", 0, "Int", w + 1, "Int", h + 1, "Int", d, "Int", d, "Ptr")
    innerRgn := DllCall("gdi32\CreateRoundRectRgn", "Int", t, "Int", t, "Int", w - t + 1, "Int", h - t + 1, "Int", di, "Int", di, "Ptr")
    ring     := DllCall("gdi32\CreateRectRgn", "Int", 0, "Int", 0, "Int", 0, "Int", 0, "Ptr")
    DllCall("gdi32\CombineRgn", "Ptr", ring, "Ptr", outerRgn, "Ptr", innerRgn, "Int", 4)   ; RGN_DIFF
    DllCall("gdi32\DeleteObject", "Ptr", outerRgn)
    DllCall("gdi32\DeleteObject", "Ptr", innerRgn)
    DllCall("SetWindowRgn", "Ptr", hwnd, "Ptr", ring, "Int", true)      ; the window now owns the region
}

HideFrame() {
    global Visible
    if Visible {
        DllCall("ShowWindow", "Ptr", Outer.Hwnd, "Int", 0)
        if IsObject(Inner)
            DllCall("ShowWindow", "Ptr", Inner.Hwnd, "Int", 0)
        Visible := false
    }
}

Excluded() {
    try exe := WinGetProcessName("A")
    catch
        return false
    for e in EXCLUDE_EXE
        if exe = e
            return true
    return false
}

; Desktop: Progman or WorkerW, depending on Windows version / wallpaper mode
OnDesktop() => WinActive("ahk_class Progman") || WinActive("ahk_class WorkerW")

ScreenW() => DllCall("GetSystemMetrics", "Int", 0)
ScreenH() => DllCall("GetSystemMetrics", "Int", 1)

OnMouseMode(wParam, *) {
    global Paused := wParam ? true : false
    if Paused
        HideFrame()
}

; Exit when UR02.ahk is no longer running
CheckParent() {
    if !ProcessExist(ParentPid)
        ExitApp()
}
