#Requires AutoHotkey v2.0
#SingleInstance Force
;============================================================================
;  Maintenance Curtain  -  Tool "màn bảo trì / privacy screen" cho remote support
;  By Duy Anh  |  AutoHotkey v2  |  1 file .exe, không cần cài runtime
;----------------------------------------------------------------------------
;  CÁCH HOẠT ĐỘNG (tóm tắt):
;   - Khi BẬT: hiện 1 lớp phủ ĐEN toàn màn hình phía MÁY KHÁCH, khóa phím+chuột
;     VẬT LÝ của khách, nhưng VẪN cho input từ xa (TeamViewer/UltraViewer -
;     "injected input") đi qua => bạn remote vẫn thao tác bình thường.
;   - Lớp phủ được đánh dấu "loại khỏi ảnh chụp/quay màn" (WDA_EXCLUDEFROMCAPTURE):
;     MÀN HÌNH VẬT LÝ của khách thấy màn đen, còn BẠN (xem qua remote) thấy
;     desktop thật bên dưới để làm việc. Đây là API chuẩn của Windows.
;   - Mở khóa bằng tổ hợp phím bí mật (mặc định Ctrl+Alt+Shift+F12, nhấn 5 lần).
;   - AN TOÀN: tự khôi phục khi thoát/crash; tự mở khóa sau thời gian tối đa,
;     hoặc khi không còn thao tác từ xa trong X giây (bạn rớt mạng).
;============================================================================

; ---------- Hằng số Win32 ----------
global WH_KEYBOARD_LL := 13
global WH_MOUSE_LL    := 14
global LLKHF_INJECTED := 0x10
global LLMHF_INJECTED := 0x01
global GWL_EXSTYLE    := -20
global WS_EX_LAYERED     := 0x00080000
global WS_EX_TRANSPARENT := 0x00000020
global WS_EX_TOOLWINDOW  := 0x00000080
global LWA_ALPHA := 0x02
global WDA_EXCLUDEFROMCAPTURE := 0x11
global ES_CONTINUOUS       := 0x80000000
global ES_SYSTEM_REQUIRED  := 0x00000001
global ES_DISPLAY_REQUIRED := 0x00000002

; ---------- Trạng thái toàn cục ----------
global gActive := false
global gKbHook := 0
global gMouseHook := 0
global gKbCB := 0
global gMouseCB := 0
global gOverlay := 0
global gMainGui := 0
global gUnlockCount := 0
global gLastInjectedTick := 0
global gActivateTick := 0
global gConfig := Map()

; Phân tích tổ hợp mở khóa (dùng để dò ngay trong hook -> chạy cả 2 phía)
global gNeedCtrl := false, gNeedAlt := false, gNeedShift := false, gNeedWin := false
global gMainVK := 0x7B           ; mặc định F12
global gMainKeyDown := false
; tự theo dõi phím bổ trợ (vì phím vật lý bị chặn thì GetAsyncKeyState không còn đáng tin)
global gCtrlDown := false, gAltDown := false, gShiftDown := false, gWinDown := false

; ---------- Trạng thái mở khóa (phát hiện tổ hợp trong hook, cả 2 phía) ----------
global gBlockKb := false
global gBlockMouse := false
global gReqCtrl := false, gReqAlt := false, gReqShift := false, gReqWin := false
global gMainVK := 0x7B          ; F12
global gDownMods := Map()       ; các phím bổ trợ đang giữ (tự theo dõi vì input bị chặn)

global CFG_FILE := A_ScriptDir "\config.ini"
global LOG_FILE := A_ScriptDir "\curtain.log"

; ---------- Mẫu màn bảo trì sẵn ----------
global TEMPLATES := Map(
    "1. Bảo trì tiêu chuẩn", Map(
        "Title", "ĐANG BẢO TRÌ HỆ THỐNG - VUI LÒNG KHÔNG TẮT MÁY",
        "Subtitle", "Kỹ thuật viên đang xử lý từ xa, vui lòng không chạm vào máy."),
    "2. Cập nhật / đồng bộ", Map(
        "Title", "HỆ THỐNG ĐANG CẬP NHẬT",
        "Subtitle", "Đang đồng bộ dữ liệu, quá trình có thể mất vài phút..."),
    "3. Quét & tối ưu", Map(
        "Title", "ĐANG QUÉT & TỐI ƯU HỆ THỐNG",
        "Subtitle", "Vui lòng giữ nguyên trạng thái máy cho tới khi hoàn tất."),
    "4. Trống (chỉ màn đen)", Map(
        "Title", "",
        "Subtitle", ""))

OnExit(ExitHandler)
OnError(ErrHandler)
LoadConfig()
BuildMainGui()
return

;============================================================================
;  CẤU HÌNH
;============================================================================
LoadConfig() {
    global gConfig, CFG_FILE
    def := Map(
        "Title",              "ĐANG BẢO TRÌ HỆ THỐNG - VUI LÒNG KHÔNG TẮT MÁY",
        "Subtitle",           "Kỹ thuật viên đang xử lý từ xa, vui lòng không chạm vào máy.",
        "LogoPath",           "",
        "UnlockHotkey",       "^!+F12",
        "PressCount",         "5",
        "BlockKeyboard",      "1",
        "BlockMouse",         "1",
        "PreventSleep",       "1",
        "ExcludeFromCapture", "1",
        "HideTaskbar",        "1",
        "AutoRestoreMinutes", "120",
        "TechIdleSeconds",    "180",
        "Progress",           "0")
    for k, v in def
        gConfig[k] := IniRead(CFG_FILE, "General", k, v)
}

SaveConfig() {
    global gConfig, CFG_FILE
    for k, v in gConfig
        IniWrite(v, CFG_FILE, "General", k)
}

Log(msg) {
    global LOG_FILE
    line := "[" FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss") "] " msg "`n"
    try FileAppend(line, LOG_FILE, "UTF-8")
}

;============================================================================
;  PANEL ĐIỀU KHIỂN
;============================================================================
BuildMainGui() {
    global gMainGui, gConfig, TEMPLATES
    g := Gui("+Resize", "Maintenance Curtain - Bảng điều khiển")
    g.MarginX := 12, g.MarginY := 10
    g.SetFont("s9", "Segoe UI")

    g.Add("Text", "xm w520", "MÀN BẢO TRÌ KHI REMOTE - che màn hình phía khách, bạn vẫn thao tác từ xa.")

    ; --- Mẫu ---
    g.Add("Text", "xm y+10 w90", "Mẫu:")
    names := []
    for name in TEMPLATES
        names.Push(name)
    ddl := g.Add("DropDownList", "x+6 yp-3 w420 vTemplate Choose1", names)
    ddl.OnEvent("Change", ApplyTemplate)

    g.Add("Text", "xm y+10 w90", "Tiêu đề:")
    g.Add("Edit", "x+6 yp-3 w420 vTitle", gConfig["Title"])

    g.Add("Text", "xm y+8 w90", "Phụ đề:")
    g.Add("Edit", "x+6 yp-3 w420 vSubtitle", gConfig["Subtitle"])

    g.Add("Text", "xm y+8 w90", "Logo (ảnh):")
    g.Add("Edit", "x+6 yp-3 w330 vLogoPath", gConfig["LogoPath"])
    g.Add("Button", "x+6 yp-1 w84", "Chọn ảnh...").OnEvent("Click", BrowseLogo)

    ; --- Tiến độ ---
    g.Add("Text", "xm y+12 w90", "Tiến độ:")
    g.Add("Edit", "x+6 yp-3 w60 vProgress Number", gConfig["Progress"])
    g.Add("UpDown", "Range0-100", gConfig["Progress"])
    g.Add("Text", "x+6 yp+3", "%  (0 = ẩn thanh tiến độ)")

    ; --- Cô lập máy khách ---
    g.Add("GroupBox", "xm y+14 w250 h152", "Cô lập máy khách")
    g.Add("CheckBox", "xp+12 yp+24 vBlockKeyboard", "Khóa bàn phím khách").Value := gConfig["BlockKeyboard"]
    g.Add("CheckBox", "xp y+6 vBlockMouse", "Khóa chuột khách").Value := gConfig["BlockMouse"]
    g.Add("CheckBox", "xp y+6 vPreventSleep", "Chống máy sleep").Value := gConfig["PreventSleep"]
    g.Add("CheckBox", "xp y+6 vExcludeFromCapture", "Ẩn màn đen khỏi remote (WDA)").Value := gConfig["ExcludeFromCapture"]
    g.Add("CheckBox", "xp y+6 vHideTaskbar", "Ẩn thanh taskbar khi bật").Value := gConfig["HideTaskbar"]

    ; --- Phím mở khóa & an toàn ---
    g.Add("GroupBox", "x+14 ym+250 w250 h130", "Phím mở khóa & an toàn")
    g.Add("Text", "xp+12 yp+22", "Hotkey mở khóa:")
    g.Add("Edit", "x+6 yp-3 w110 vUnlockHotkey", gConfig["UnlockHotkey"])
    g.Add("Text", "xp-124 y+10", "Số lần nhấn:")
    g.Add("Edit", "x+6 yp-3 w50 vPressCount Number", gConfig["PressCount"])
    g.Add("Text", "xp-70 y+10", "Tự mở sau (phút):")
    g.Add("Edit", "x+6 yp-3 w50 vAutoRestoreMinutes Number", gConfig["AutoRestoreMinutes"])
    g.Add("Text", "xp-104 y+10", "Mất remote > (giây):")
    g.Add("Edit", "x+6 yp-3 w50 vTechIdleSeconds Number", gConfig["TechIdleSeconds"])

    ; --- Nút ---
    g.Add("Button", "xm y+16 w250 h44 vBtnActivate", "BẬT MÀN ĐEN").OnEvent("Click", (*) => Activate())
    g.Add("Button", "x+14 w120 h44", "Lưu cấu hình").OnEvent("Click", (*) => (PullGui(), SaveConfig(), Log("Đã lưu cấu hình")))
    g.Add("Button", "x+10 w110 h44", "Thu nhỏ").OnEvent("Click", (*) => g.Minimize())

    ; --- Nhật ký ---
    g.Add("Text", "xm y+12", "Phím mở khóa hiện tại: " FormatHotkeyLabel())
    g.Add("Edit", "xm y+6 w520 h90 vLogBox +ReadOnly +Multi", "")

    g.OnEvent("Close", (*) => OnAppExit())
    g.OnEvent("Escape", (*) => g.Minimize())
    gMainGui := g
    g.Show("w544 h560")
    RefreshLog()
    SetTimer(RefreshLog, 1500)
}

FormatHotkeyLabel() {
    global gConfig
    return HumanHotkey(gConfig["UnlockHotkey"]) "  (" gConfig["PressCount"] " lần, mở được từ cả 2 phía)"
}

; "^!+F12" -> "Ctrl + Alt + Shift + F12"
HumanHotkey(hk) {
    hk := Trim(hk)
    parts := []
    i := 1
    while (i <= StrLen(hk)) {
        c := SubStr(hk, i, 1)
        if (c = "^")
            parts.Push("Ctrl")
        else if (c = "!")
            parts.Push("Alt")
        else if (c = "+")
            parts.Push("Shift")
        else if (c = "#")
            parts.Push("Win")
        else
            break
        i += 1
    }
    key := SubStr(hk, i)
    if (key != "")
        parts.Push(StrUpper(key))
    out := ""
    for p in parts
        out .= (out = "" ? "" : " + ") p
    return out
}

ApplyTemplate(ctrl, *) {
    global TEMPLATES, gMainGui
    name := ctrl.Text
    if TEMPLATES.Has(name) {
        t := TEMPLATES[name]
        gMainGui["Title"].Value := t["Title"]
        gMainGui["Subtitle"].Value := t["Subtitle"]
    }
}

BrowseLogo(*) {
    global gMainGui
    f := FileSelect(1, , "Chọn ảnh logo", "Ảnh (*.png; *.jpg; *.jpeg; *.bmp; *.gif)")
    if f
        gMainGui["LogoPath"].Value := f
}

; Đọc giá trị từ GUI vào gConfig
PullGui() {
    global gMainGui, gConfig
    keys := ["Title","Subtitle","LogoPath","UnlockHotkey","PressCount","BlockKeyboard",
             "BlockMouse","PreventSleep","ExcludeFromCapture","HideTaskbar",
             "AutoRestoreMinutes","TechIdleSeconds","Progress"]
    for k in keys
        gConfig[k] := gMainGui[k].Value
}

RefreshLog() {
    global gMainGui, LOG_FILE
    if !gMainGui
        return
    try {
        if FileExist(LOG_FILE) {
            txt := FileRead(LOG_FILE, "UTF-8")
            lines := StrSplit(txt, "`n")
            start := Max(1, lines.Length - 12)
            out := ""
            Loop lines.Length - start + 1
                out .= lines[start + A_Index - 1] "`n"
            gMainGui["LogBox"].Value := out
        }
    }
}

;============================================================================
;  BẬT / TẮT MÀN BẢO TRÌ
;============================================================================
Activate() {
    global gActive, gConfig, gMainGui, gActivateTick, gLastInjectedTick
    global gDownMods, gUnlockCount, ES_CONTINUOUS, ES_SYSTEM_REQUIRED, ES_DISPLAY_REQUIRED
    if gActive
        return
    PullGui()
    SaveConfig()

    ; phân tích tổ hợp mở khóa (dùng để nhận diện trong hook, cả phím vật lý lẫn remote)
    if !ParseHotkey(gConfig["UnlockHotkey"]) {
        MsgBox("Phím mở khóa không hợp lệ: " gConfig["UnlockHotkey"]
             . "`nVí dụ hợp lệ: ^!+F12 (Ctrl+Alt+Shift+F12).", "Lỗi", "Icon!")
        return
    }
    gDownMods := Map()
    gUnlockCount := 0

    gActive := true
    gActivateTick := A_TickCount
    gLastInjectedTick := A_TickCount

    ShowOverlay()
    InstallHooks()
    if (gConfig["PreventSleep"] = 1 || gConfig["PreventSleep"] = "1")
        DllCall("SetThreadExecutionState", "uint", ES_CONTINUOUS | ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED)
    if (gConfig["HideTaskbar"] = 1 || gConfig["HideTaskbar"] = "1")
        ToggleTaskbar(false)

    SetTimer(SafetyTick, 1000)
    gMainGui.Minimize()
    Log("BẬT màn bảo trì. Hotkey=" gConfig["UnlockHotkey"] " x" gConfig["PressCount"])
}

Deactivate(reason := "hotkey") {
    global gActive, gConfig, gMainGui
    if !gActive
        return
    gActive := false
    SetTimer(SafetyTick, 0)
    RemoveHooks()
    HideOverlay()
    DllCall("SetThreadExecutionState", "uint", ES_CONTINUOUS)   ; cho phép sleep lại
    ToggleTaskbar(true)
    try gMainGui.Restore()
    Log("TẮT màn bảo trì (" reason ").")
}

;============================================================================
;  LỚP PHỦ (OVERLAY)
;============================================================================
ShowOverlay() {
    global gOverlay, gConfig
    global WS_EX_LAYERED, WS_EX_TRANSPARENT, WS_EX_TOOLWINDOW, GWL_EXSTYLE
    global LWA_ALPHA, WDA_EXCLUDEFROMCAPTURE

    ov := Gui("-Caption +AlwaysOnTop +ToolWindow -DPIScale")
    ov.BackColor := "000000"
    ov.MarginX := 0, ov.MarginY := 0

    ; kích thước toàn bộ màn hình ảo (đa màn hình)
    vx := DllCall("GetSystemMetrics", "int", 76, "int")
    vy := DllCall("GetSystemMetrics", "int", 77, "int")
    vw := DllCall("GetSystemMetrics", "int", 78, "int")
    vh := DllCall("GetSystemMetrics", "int", 79, "int")

    cx := vw // 2
    ; Logo (nếu có)
    yPos := vh // 2 - 160
    if (gConfig["LogoPath"] != "" && FileExist(gConfig["LogoPath"])) {
        try {
            ov.Add("Picture", "x" (cx-120) " y" yPos " w240 h-1", gConfig["LogoPath"])
            yPos += 180
        }
    }
    ov.SetFont("s26 bold cFFFFFF", "Segoe UI")
    ov.Add("Text", "x0 y" yPos " w" vw " Center BackgroundTrans", gConfig["Title"])
    ov.SetFont("s14 cB0B8C4", "Segoe UI")
    ov.Add("Text", "x0 y" (yPos+56) " w" vw " Center BackgroundTrans", gConfig["Subtitle"])

    ; thanh tiến độ
    prog := gConfig["Progress"] + 0
    if (prog > 0) {
        pbw := 520, pbx := cx - pbw//2, pby := yPos + 110
        pb := ov.Add("Progress", "x" pbx " y" pby " w" pbw " h18 cAAD4FF Background333333 Range0-100", prog)
        ov.SetFont("s10 c8A94A6", "Segoe UI")
        ov.Add("Text", "x0 y" (pby+26) " w" vw " Center BackgroundTrans", prog "%")
    }

    ; (Không hiển thị bất kỳ gợi ý tổ hợp thoát nào trên màn đen - sẽ báo khách khi cần)

    ov.Show(Format("x{} y{} w{} h{} NoActivate", vx, vy, vw, vh))
    hwnd := ov.Hwnd
    gOverlay := ov

    ; style: layered + click-through (input chỉ do hook xử lý, chuột remote đi xuyên qua)
    ex := DllCall("GetWindowLongPtr", "ptr", hwnd, "int", GWL_EXSTYLE, "ptr")
    ex := ex | WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOOLWINDOW
    DllCall("SetWindowLongPtr", "ptr", hwnd, "int", GWL_EXSTYLE, "ptr", ex)
    DllCall("SetLayeredWindowAttributes", "ptr", hwnd, "uint", 0, "uchar", 255, "uint", LWA_ALPHA)

    ; loại khỏi ảnh chụp/quay màn => khách thấy đen, bạn (remote) thấy desktop thật
    if (gConfig["ExcludeFromCapture"] = 1 || gConfig["ExcludeFromCapture"] = "1") {
        ok := DllCall("user32\SetWindowDisplayAffinity", "ptr", hwnd, "uint", WDA_EXCLUDEFROMCAPTURE, "int")
        if !ok
            Log("Chú ý: SetWindowDisplayAffinity thất bại (cần Windows 10 2004+). Màn đen sẽ hiện cả phía remote.")
    }
    DllCall("SetWindowPos", "ptr", hwnd, "ptr", -1, "int", 0, "int", 0, "int", 0, "int", 0, "uint", 0x53)
}

HideOverlay() {
    global gOverlay
    if gOverlay {
        try gOverlay.Destroy()
        gOverlay := 0
    }
}

ToggleTaskbar(show) {
    try {
        hwnd := WinExist("ahk_class Shell_TrayWnd")
        if hwnd {
            if show
                WinShow("ahk_class Shell_TrayWnd")
            else
                WinHide("ahk_class Shell_TrayWnd")
        }
    }
}

;============================================================================
;  HOOK BÀN PHÍM / CHUỘT (chặn input VẬT LÝ, cho injected/remote đi qua)
;============================================================================
InstallHooks() {
    global gKbHook, gMouseHook, gKbCB, gMouseCB, gConfig, gBlockKb, gBlockMouse
    global WH_KEYBOARD_LL, WH_MOUSE_LL
    hMod := DllCall("GetModuleHandle", "ptr", 0, "ptr")
    gBlockKb    := (gConfig["BlockKeyboard"] = 1 || gConfig["BlockKeyboard"] = "1")
    gBlockMouse := (gConfig["BlockMouse"]    = 1 || gConfig["BlockMouse"]    = "1")

    ; LUÔN gắn hook bàn phím khi bật (cần để nhận tổ hợp mở khóa từ CẢ 2 phía,
    ; kể cả khi không khóa bàn phím). Việc chặn phím vật lý là tùy chọn gBlockKb.
    gKbCB := CallbackCreate(KbProc, "Fast", 3)
    gKbHook := DllCall("SetWindowsHookEx", "int", WH_KEYBOARD_LL, "ptr", gKbCB, "ptr", hMod, "uint", 0, "ptr")

    if gBlockMouse {
        gMouseCB := CallbackCreate(MouseProc, "Fast", 3)
        gMouseHook := DllCall("SetWindowsHookEx", "int", WH_MOUSE_LL, "ptr", gMouseCB, "ptr", hMod, "uint", 0, "ptr")
    }
}

RemoveHooks() {
    global gKbHook, gMouseHook, gKbCB, gMouseCB
    if gKbHook {
        DllCall("UnhookWindowsHookEx", "ptr", gKbHook), gKbHook := 0
    }
    if gMouseHook {
        DllCall("UnhookWindowsHookEx", "ptr", gMouseHook), gMouseHook := 0
    }
    if gKbCB {
        CallbackFree(gKbCB), gKbCB := 0
    }
    if gMouseCB {
        CallbackFree(gMouseCB), gMouseCB := 0
    }
}

KbProc(nCode, wParam, lParam) {
    global gActive, gBlockKb, LLKHF_INJECTED, gLastInjectedTick, gDownMods, gMainVK
    if (nCode >= 0 && gActive) {
        vk       := NumGet(lParam + 0, "uint")      ; KBDLLHOOKSTRUCT.vkCode
        flags    := NumGet(lParam + 8, "uint")      ; .flags
        injected := flags & LLKHF_INJECTED
        isDown   := (wParam = 0x100 || wParam = 0x104)   ; WM_KEYDOWN / WM_SYSKEYDOWN
        isUp     := (wParam = 0x101 || wParam = 0x105)   ; WM_KEYUP  / WM_SYSKEYUP

        ; tự theo dõi phím bổ trợ đang giữ (vì phím vật lý có thể bị chặn,
        ; GetKeyState sẽ không thấy -> phải tự đếm)
        if (ModType(vk) != "") {
            if isDown
                gDownMods[vk] := 1
            else if (isUp && gDownMods.Has(vk))
                gDownMods.Delete(vk)
        }

        if injected
            gLastInjectedTick := A_TickCount

        ; nhận tổ hợp mở khóa - hoạt động cho CẢ phím vật lý (khách) lẫn remote (bạn)
        if (isDown && vk = gMainVK && ModsOk())
            CheckUnlock()

        ; chặn phím vật lý của khách nếu đang bật khóa (input remote luôn cho qua)
        if (!injected && gBlockKb)
            return 1
    }
    return DllCall("CallNextHookEx", "ptr", 0, "int", nCode, "ptr", wParam, "ptr", lParam, "ptr")
}

MouseProc(nCode, wParam, lParam) {
    global gActive, gBlockMouse, LLMHF_INJECTED, gLastInjectedTick
    if (nCode >= 0 && gActive) {
        flags := NumGet(lParam + 12, "uint")       ; MSLLHOOKSTRUCT.flags
        if (flags & LLMHF_INJECTED)
            gLastInjectedTick := A_TickCount
        else if gBlockMouse
            return 1
    }
    return DllCall("CallNextHookEx", "ptr", 0, "int", nCode, "ptr", wParam, "ptr", lParam, "ptr")
}

;--- Phân loại phím bổ trợ ---
ModType(vk) {
    switch vk {
        case 0x11, 0xA2, 0xA3: return "ctrl"    ; Ctrl / LCtrl / RCtrl
        case 0x12, 0xA4, 0xA5: return "alt"     ; Alt  / LAlt  / RAlt
        case 0x10, 0xA0, 0xA1: return "shift"   ; Shift/ LShift/ RShift
        case 0x5B, 0x5C:       return "win"     ; LWin / RWin
    }
    return ""
}
HeldCtrl() {
    global gDownMods
    return gDownMods.Has(0x11) || gDownMods.Has(0xA2) || gDownMods.Has(0xA3)
}
HeldAlt() {
    global gDownMods
    return gDownMods.Has(0x12) || gDownMods.Has(0xA4) || gDownMods.Has(0xA5)
}
HeldShift() {
    global gDownMods
    return gDownMods.Has(0x10) || gDownMods.Has(0xA0) || gDownMods.Has(0xA1)
}
HeldWin() {
    global gDownMods
    return gDownMods.Has(0x5B) || gDownMods.Has(0x5C)
}

ModsOk() {
    global gReqCtrl, gReqAlt, gReqShift, gReqWin
    return (!gReqCtrl  || HeldCtrl())
        && (!gReqAlt   || HeldAlt())
        && (!gReqShift || HeldShift())
        && (!gReqWin   || HeldWin())
}

;============================================================================
;  MỞ KHÓA + AN TOÀN
;============================================================================
; Gọi từ trong hook -> KHÔNG gỡ hook/đụng GUI ngay tại đây; hoãn ra luồng chính.
CheckUnlock() {
    global gUnlockCount, gConfig
    gUnlockCount += 1
    SetTimer(ResetUnlockCount, -2000)
    need := gConfig["PressCount"] + 0
    if (need < 1)
        need := 1
    if (gUnlockCount >= need) {
        gUnlockCount := 0
        SetTimer(DoUnlock, -1)      ; chạy Deactivate ngoài callback hook cho an toàn
    }
}

DoUnlock() {
    Deactivate("tổ hợp mở khóa")
}

ResetUnlockCount() {
    global gUnlockCount
    gUnlockCount := 0
}

;--- Phân tích chuỗi hotkey kiểu AHK (^ Ctrl, ! Alt, + Shift, # Win) ---
ParseHotkey(hk) {
    global gReqCtrl, gReqAlt, gReqShift, gReqWin, gMainVK
    gReqCtrl := gReqAlt := gReqShift := gReqWin := false
    hk := Trim(hk)
    i := 1
    while (i <= StrLen(hk)) {
        c := SubStr(hk, i, 1)
        if (c = "^")
            gReqCtrl := true
        else if (c = "!")
            gReqAlt := true
        else if (c = "+")
            gReqShift := true
        else if (c = "#")
            gReqWin := true
        else
            break
        i += 1
    }
    key := SubStr(hk, i)
    vk := KeyNameToVK(key)
    if (vk = 0)
        return false
    gMainVK := vk
    return true
}

KeyNameToVK(key) {
    key := Trim(key)
    if (key = "")
        return 0
    ; F1..F24
    if RegExMatch(key, "i)^F(\d{1,2})$", &m) {
        n := m[1] + 0
        if (n >= 1 && n <= 24)
            return 0x70 + (n - 1)      ; VK_F1 = 0x70
        return 0
    }
    ; chữ cái / chữ số đơn
    if (StrLen(key) = 1) {
        ch := Ord(StrUpper(key))
        if ((ch >= 0x41 && ch <= 0x5A) || (ch >= 0x30 && ch <= 0x39))
            return ch
    }
    ; vài phím thường dùng
    named := Map(
        "Space",0x20, "Enter",0x0D, "Return",0x0D, "Esc",0x1B, "Escape",0x1B,
        "Tab",0x09, "Insert",0x2D, "Ins",0x2D, "Delete",0x2E, "Del",0x2E,
        "Home",0x24, "End",0x23, "PgUp",0x21, "PgDn",0x22,
        "Up",0x26, "Down",0x28, "Left",0x25, "Right",0x27,
        "Pause",0x13, "ScrollLock",0x91, "PrintScreen",0x2C, "NumLock",0x90,
        "Backspace",0x08, "BS",0x08)
    for name, code in named
        if (StrLower(key) = StrLower(name))
            return code
    return 0
}

; Chạy mỗi giây: tự mở khóa theo thời gian tối đa, hoặc khi mất kết nối remote.
SafetyTick() {
    global gActive, gConfig, gActivateTick, gLastInjectedTick
    if !gActive
        return
    maxMin := gConfig["AutoRestoreMinutes"] + 0
    if (maxMin > 0 && (A_TickCount - gActivateTick) > maxMin * 60000) {
        Deactivate("hết thời gian tối đa")
        return
    }
    idleSec := gConfig["TechIdleSeconds"] + 0
    if (idleSec > 0 && (A_TickCount - gLastInjectedTick) > idleSec * 1000) {
        Deactivate("mất thao tác từ xa")
        return
    }
    ; giữ overlay luôn trên cùng
    global gOverlay
    if gOverlay
        DllCall("SetWindowPos", "ptr", gOverlay.Hwnd, "ptr", -1, "int", 0, "int", 0, "int", 0, "int", 0, "uint", 0x53)
}

;============================================================================
;  THOÁT AN TOÀN
;============================================================================
OnAppExit(*) {
    CleanupAndExit()
}

CleanupAndExit() {
    global gActive
    if gActive
        Deactivate("thoát ứng dụng")
    ExitApp()
}

; Mọi trường hợp thoát (kể cả lỗi) -> khôi phục
ExitHandler(*) {
    global gActive, ES_CONTINUOUS
    try RemoveHooks()
    try HideOverlay()
    try ToggleTaskbar(true)
    try DllCall("SetThreadExecutionState", "uint", ES_CONTINUOUS)
    return 0
}

ErrHandler(err, mode) {
    ; nếu đang bật mà gặp lỗi -> mở khóa để không kẹt khách
    global gActive
    if gActive {
        try Deactivate("lỗi: " err.Message)
    }
    Log("LỖI: " err.Message)
    return false   ; vẫn hiện lỗi mặc định
}
