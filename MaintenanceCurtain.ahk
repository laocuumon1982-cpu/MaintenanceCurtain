#Requires AutoHotkey v2.0
#SingleInstance Force
;============================================================================
;  Maintenance Curtain  -  Tool "màn bảo trì / privacy screen" cho remote support
;  By Duy Anh  |  AutoHotkey v2  |  1 file .exe, không cần cài runtime
;----------------------------------------------------------------------------
;  - Khi BẬT: phủ màn ĐEN phía MÁY KHÁCH, khóa phím+chuột VẬT LÝ của khách,
;    nhưng cho input từ xa (TeamViewer/UltraViewer) đi qua => bạn vẫn thao tác.
;  - Lớp phủ dùng WDA_EXCLUDEFROMCAPTURE: khách thấy đen, bạn (remote) thấy
;    desktop thật. Mở khóa bằng tổ hợp bí mật (mặc định Shift+A x5), 2 phía.
;  - AN TOÀN: tự khôi phục khi thoát/crash; tự mở sau thời gian tối đa / khi
;    mất thao tác từ xa. KHÔNG dùng driver nhân, KHÔNG đọc mật khẩu app nào.
;============================================================================

; ---------- Hằng số Win32 ----------
global WH_KEYBOARD_LL := 13, WH_MOUSE_LL := 14
global LLKHF_INJECTED := 0x10, LLMHF_INJECTED := 0x01
global GWL_EXSTYLE := -20
global WS_EX_LAYERED := 0x00080000, WS_EX_TRANSPARENT := 0x00000020, WS_EX_TOOLWINDOW := 0x00000080
global LWA_ALPHA := 0x02, WDA_EXCLUDEFROMCAPTURE := 0x11
global ES_CONTINUOUS := 0x80000000, ES_SYSTEM_REQUIRED := 0x00000001, ES_DISPLAY_REQUIRED := 0x00000002

; ---------- Màu giao diện (tối, kiểu AEGIS) ----------
global C_BG := "0E1726", C_PANEL := "16233B", C_LINE := "26324C"
global C_TXT := "E6EAF2", C_MUT := "8A94A6"
global C_BLUE := "2563EB", C_GREEN := "22C55E", C_ORANGE := "E0982A", C_RED := "E05A5A"
global C_BTN := "223052"

; ---------- Trạng thái toàn cục ----------
global gActive := false
global gKbHook := 0, gMouseHook := 0, gKbCB := 0, gMouseCB := 0
global gOverlay := 0, gMainGui := 0
global gUnlockCount := 0, gLastInjectedTick := 0, gActivateTick := 0
global gConfig := Map()
global gBlockedCount := 0
global gCursorsHidden := false
global gPrevMute := 0
global gDdcApplied := false, gDdcMon := 0, gDdcSaved := 0
global gProgCtrl := 0, gProgText := 0, gAutoProg := 0

; Nhận tổ hợp mở khóa ngay trong hook (chạy cả 2 phía)
global gBlockKb := false, gBlockMouse := false
global gReqCtrl := false, gReqAlt := false, gReqShift := false, gReqWin := false
global gMainVK := 0x41            ; mặc định 'A'
global gDownMods := Map()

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
    "4. Trống (chỉ màn đen)", Map("Title", "", "Subtitle", ""))

global gSelfTest := false
for a in A_Args {
    if (a = "--selftest")
        gSelfTest := true
}
if gSelfTest {
    SelfTest()
    return
}

OnExit(ExitHandler)
OnError(ErrHandler)
LoadConfig()
BuildMainGui()
return

; Dựng GUI trong try để bắt lỗi option control lúc chạy (dùng trong CI).
SelfTest() {
    res := "OK"
    try {
        LoadConfig()
        BuildMainGui()
    } catch as e {
        res := "FAIL: " e.Message " @line " e.Line
    }
    try FileDelete(A_ScriptDir "\selftest_result.txt")
    try FileAppend(res "`n", A_ScriptDir "\selftest_result.txt", "UTF-8")
    ExitApp(res = "OK" ? 0 : 1)
}

;============================================================================
;  CẤU HÌNH
;============================================================================
LoadConfig() {
    global gConfig, CFG_FILE
    def := Map(
        "Title",              "ĐANG BẢO TRÌ HỆ THỐNG - VUI LÒNG KHÔNG TẮT MÁY",
        "Subtitle",           "Kỹ thuật viên đang xử lý từ xa, vui lòng không chạm vào máy.",
        "LogoPath",           "",
        "UnlockHotkey",       "+a",
        "PressCount",         "5",
        "BlockKeyboard",      "1",
        "BlockMouse",         "1",
        "MuteSpeakers",       "1",
        "HideCursor",         "1",
        "PreventSleep",       "1",
        "ExcludeFromCapture", "1",
        "HideTaskbar",        "1",
        "DdcBrightness",      "0",
        "PureBlack",          "0",
        "AutoProgress",       "0",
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
    try FileAppend("[" FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss") "] " msg "`n", LOG_FILE, "UTF-8")
}

On(key) {
    global gConfig
    return (gConfig[key] = 1 || gConfig[key] = "1")
}

;============================================================================
;  PANEL ĐIỀU KHIỂN (giao diện tối)
;============================================================================
BuildMainGui() {
    global gMainGui, gConfig, TEMPLATES, gSelfTest
    global C_BG, C_PANEL, C_LINE, C_TXT, C_MUT, C_BLUE, C_GREEN, C_BTN

    g := Gui("-DPIScale", "Maintenance Curtain")
    g.BackColor := C_BG
    g.MarginX := 16, g.MarginY := 12
    g.SetFont("s10", "Segoe UI")
    W := 780, LX := 16, RX := 404, COLW := 360

    ; ----- Thanh tiêu đề + nút hành động -----
    g.SetFont("s15 bold", "Segoe UI")
    g.Add("Text", "x16 y14 w280 h40 +0x200 c" C_TXT " BackgroundTrans", "🛡  CURTAIN")
    g.SetFont("s10 bold", "Segoe UI")
    Btn(g, "x300 y14 w196 h40", "BẬT MÀN ĐEN", C_BLUE, "FFFFFF", (*) => TogglePower(), "vBtnPower")
    Btn(g, "x504 y14 w88 h40", "Chuông", C_BTN, C_TXT, (*) => RingBell())
    Btn(g, "x600 y14 w80 h40", "Mini",   C_BTN, C_TXT, (*) => g.Minimize())
    Btn(g, "x688 y14 w76 h40", "Xong",   C_BTN, C_TXT, (*) => Deactivate("nút Xong"))

    ; ----- Chip trạng thái -----
    g.SetFont("s9 bold", "Segoe UI")
    g.Add("Text", "x16 y66 w210 h24 +0x200 c" C_ORANGE " vChipState BackgroundTrans", "● CHƯA KÍCH HOẠT")
    g.Add("Text", "x232 y66 w130 h24 +0x200 c" C_MUT " vChipWDA BackgroundTrans", "WDA: BẬT")
    g.Add("Text", "x368 y66 w160 h24 +0x200 c" C_MUT " vChipAdmin BackgroundTrans", "Admin: ?")
    g.Add("Text", "x534 y66 w230 h24 +0x200 c" C_MUT " vChipBlocked BackgroundTrans", "Chặn: 0")
    Line(g, 16, 98, W-32)

    ; ================= CỘT TRÁI: 2. CÔ LẬP MÁY KHÁCH =================
    g.SetFont("s11 bold", "Segoe UI")
    g.Add("Text", "x" LX " y110 w" COLW " c" C_BLUE " BackgroundTrans", "2. CÔ LẬP MÁY KHÁCH")
    g.SetFont("s10", "Segoe UI")
    y := 142
    Chk(g, LX, y, "vBlockKeyboard", "Khóa bàn phím khách", gConfig["BlockKeyboard"]), y += 30
    Chk(g, LX, y, "vBlockMouse",    "Khóa chuột khách", gConfig["BlockMouse"]), y += 30
    Chk(g, LX, y, "vMuteSpeakers",  "Tắt loa khách", gConfig["MuteSpeakers"]), y += 30
    Chk(g, LX, y, "vHideCursor",    "Ẩn trỏ chuột", gConfig["HideCursor"]), y += 30
    Chk(g, LX, y, "vPreventSleep",  "Chống máy sleep", gConfig["PreventSleep"]), y += 30
    Chk(g, LX, y, "vExcludeFromCapture", "Ẩn màn đen khỏi remote (WDA)", gConfig["ExcludeFromCapture"]), y += 30
    Chk(g, LX, y, "vHideTaskbar",   "Ẩn thanh taskbar khi bật", gConfig["HideTaskbar"]), y += 30
    Chk(g, LX, y, "vDdcBrightness", "Hạ đèn nền 0% (DDC-CI, nếu hỗ trợ)", gConfig["DdcBrightness"]), y += 32
    g.SetFont("s9", "Segoe UI")
    g.Add("Text", "x" LX " y" y " w" COLW " c" C_MUT " BackgroundTrans", "Tự khôi phục an toàn khi thoát.")

    ; ================= CỘT PHẢI: 3. MÀN HÌNH ĐEN & TIẾN ĐỘ =================
    g.SetFont("s11 bold", "Segoe UI")
    g.Add("Text", "x" RX " y110 w" COLW " c" C_BLUE " BackgroundTrans", "3. MÀN HÌNH ĐEN & TIẾN ĐỘ")
    g.SetFont("s10", "Segoe UI")
    names := []
    for name in TEMPLATES
        names.Push(name)
    g.Add("Text", "x" RX " y144 w64 c" C_TXT " BackgroundTrans", "Mẫu:")
    ddl := g.Add("DropDownList", "x" (RX+68) " y140 w292 Choose1 vTemplate", names)
    ddl.OnEvent("Change", ApplyTemplate)

    g.Add("Text", "x" RX " y186 w64 c" C_TXT " BackgroundTrans", "Tiêu đề:")
    g.Add("Edit", "x" (RX+68) " y182 w292 c" C_TXT " Background" C_PANEL " vTitle", gConfig["Title"])
    g.Add("Text", "x" RX " y224 w64 c" C_TXT " BackgroundTrans", "Phụ đề:")
    g.Add("Edit", "x" (RX+68) " y220 w292 c" C_TXT " Background" C_PANEL " vSubtitle", gConfig["Subtitle"])

    g.Add("Text", "x" RX " y262 w64 c" C_TXT " BackgroundTrans", "Logo:")
    g.Add("Edit", "x" (RX+68) " y258 w204 c" C_TXT " Background" C_PANEL " vLogoPath", gConfig["LogoPath"])
    Btn(g, "x" (RX+278) " y258 w82 h28", "Chọn...", C_BTN, C_TXT, BrowseLogo)

    g.Add("Text", "x" RX " y300 w70 c" C_TXT " BackgroundTrans", "Tiến độ:")
    g.Add("Edit", "x" (RX+74) " y296 w60 c" C_TXT " Background" C_PANEL " Number vProgress", gConfig["Progress"])
    g.Add("UpDown", "Range0-100", gConfig["Progress"])
    g.Add("Text", "x" (RX+140) " y300 w18 c" C_MUT " BackgroundTrans", "%")
    Chk(g, RX+168, 299, "vAutoProgress", "Tự động", gConfig["AutoProgress"])

    Chk(g, RX, 334, "vPureBlack", "Đen tuyền (ẩn hết chữ/logo)", gConfig["PureBlack"])
    Btn(g, "x" RX " y366 w176 h36", "Áp dụng (đang bật)", C_BTN, C_TXT, (*) => ApplyLive())
    Btn(g, "x" (RX+188) " y366 w172 h36", "Xem thử 3 giây", C_BTN, C_TXT, (*) => PreviewOverlay())

    ; ================= 4. PHÍM MỞ KHÓA =================
    Line(g, 16, 416, W-32)
    g.SetFont("s11 bold", "Segoe UI")
    g.Add("Text", "x16 y426 w300 c" C_BLUE " BackgroundTrans", "4. PHÍM MỞ KHÓA (2 phía)")
    g.SetFont("s10", "Segoe UI")

    ; đọc tổ hợp hiện tại để set sẵn
    pm := ParseHotkeyToUI(gConfig["UnlockHotkey"])
    Chk(g, 16, 460, "vUkCtrl", "Ctrl", pm["ctrl"])
    Chk(g, 104, 460, "vUkAlt", "Alt", pm["alt"])
    Chk(g, 178, 460, "vUkShift", "Shift", pm["shift"])
    keyList := ["A","B","C","D","E","S","X","Z","F8","F9","F10","F11","F12","Space","Esc","Pause"]
    g.Add("Text", "x264 y462 w44 c" C_TXT " BackgroundTrans", "Phím:")
    kddl := g.Add("DropDownList", "x310 y457 w96 vUkKey", keyList)
    SelectDdl(kddl, pm["key"])
    g.Add("Text", "x420 y462 w58 c" C_TXT " BackgroundTrans", "Số lần:")
    cddl := g.Add("DropDownList", "x480 y457 w66 vUkCount", ["1","2","3","4","5","6","7","8"])
    SelectDdl(cddl, gConfig["PressCount"])
    Btn(g, "x560 y457 w92 h30", "Lưu", C_BTN, C_TXT, (*) => (PullGui(), SaveConfig(), UpdateHotkeyLabel(), Log("Đã lưu cấu hình")))
    g.SetFont("s9", "Segoe UI")
    g.Add("Text", "x16 y496 w740 c" C_MUT " vHotkeyLabel BackgroundTrans", "")
    g.SetFont("s10", "Segoe UI")

    ; an toàn
    g.Add("Text", "x16 y530 w160 c" C_TXT " BackgroundTrans", "Tự mở sau (phút):")
    g.Add("Edit", "x184 y526 w66 c" C_TXT " Background" C_PANEL " Number vAutoRestoreMinutes", gConfig["AutoRestoreMinutes"])
    g.Add("Text", "x280 y530 w180 c" C_TXT " BackgroundTrans", "Mất remote > (giây):")
    g.Add("Edit", "x464 y526 w66 c" C_TXT " Background" C_PANEL " Number vTechIdleSeconds", gConfig["TechIdleSeconds"])

    ; ================= NHẬT KÝ =================
    Line(g, 16, 566, W-32)
    g.SetFont("s11 bold", "Segoe UI")
    g.Add("Text", "x16 y576 w300 c" C_BLUE " BackgroundTrans", "NHẬT KÝ HOẠT ĐỘNG")
    g.SetFont("s9", "Consolas")
    g.Add("Edit", "x16 y602 w" (W-32) " h104 c" C_GREEN " Background0A1020 +ReadOnly +Multi vLogBox", "")

    g.OnEvent("Close", (*) => OnAppExit())
    g.OnEvent("Escape", (*) => g.Minimize())
    gMainGui := g
    UpdateHotkeyLabel()
    UpdateChips()
    if gSelfTest
        return
    g.Show("w" W " h724")
    RefreshLog()
    SetTimer(RefreshLog, 1500)
    SetTimer(UpdateChips, 1000)
}

; ----- Helper tạo nút dạng Text (để tô màu tối) -----
Btn(g, pos, label, bg, fg, cb, vname := "") {
    opt := pos " Center +0x200 Border c" fg " Background" bg (vname != "" ? " " vname : "")
    c := g.Add("Text", opt, label)
    c.OnEvent("Click", cb)
    return c
}
Chk(g, x, y, vname, label, val) {
    global C_TXT
    c := g.Add("CheckBox", "x" x " y" y " c" C_TXT " " vname, label)
    c.Value := val
    return c
}
Line(g, x, y, w) {
    global C_LINE
    g.Add("Text", "x" x " y" y " w" w " h1 Background" C_LINE)
}
SelectDdl(ddl, val) {
    val := Trim(val)
    try ddl.Choose(val)
    if (ddl.Text = "")
        ddl.Choose(1)
}

UpdateHotkeyLabel() {
    global gMainGui, gConfig
    if gMainGui
        gMainGui["HotkeyLabel"].Value := "Tổ hợp mở khóa hiện tại: " HumanHotkey(gConfig["UnlockHotkey"])
            . "  ×" gConfig["PressCount"] "  (mở được từ cả máy khách lẫn remote)"
}

UpdateChips() {
    global gMainGui, gActive, gBlockedCount, C_GREEN, C_ORANGE, C_MUT
    if !gMainGui
        return
    st := gMainGui["ChipState"]
    if gActive {
        st.Value := "● ĐANG KHÓA"
        st.SetFont("c" C_GREEN)
    } else {
        st.Value := "● CHƯA KÍCH HOẠT"
        st.SetFont("c" C_ORANGE)
    }
    gMainGui["ChipWDA"].Value := "WDA: " (On("ExcludeFromCapture") ? "BẬT" : "TẮT")
    gMainGui["ChipAdmin"].Value := "Admin: " (A_IsAdmin ? "CÓ" : "KHÔNG")
    gMainGui["ChipBlocked"].Value := "Chặn: " gBlockedCount
    gMainGui["BtnPower"].Value := gActive ? "TẮT MÀN ĐEN" : "BẬT MÀN ĐEN"
}

;============================================================================
;  Tiện ích hotkey
;============================================================================
ParseHotkeyToUI(hk) {
    m := Map("ctrl",0,"alt",0,"shift",0,"win",0,"key","A")
    hk := Trim(hk), i := 1
    while (i <= StrLen(hk)) {
        c := SubStr(hk, i, 1)
        if (c = "^")
            m["ctrl"] := 1
        else if (c = "!")
            m["alt"] := 1
        else if (c = "+")
            m["shift"] := 1
        else if (c = "#")
            m["win"] := 1
        else
            break
        i += 1
    }
    key := SubStr(hk, i)
    if (key != "")
        m["key"] := StrUpper(key)
    return m
}

HumanHotkey(hk) {
    hk := Trim(hk), parts := [], i := 1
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
        gMainGui["Title"].Value := TEMPLATES[name]["Title"]
        gMainGui["Subtitle"].Value := TEMPLATES[name]["Subtitle"]
    }
}

BrowseLogo(*) {
    global gMainGui
    f := FileSelect(1, , "Chọn ảnh logo", "Ảnh (*.png; *.jpg; *.jpeg; *.bmp; *.gif)")
    if f
        gMainGui["LogoPath"].Value := f
}

; Đọc GUI -> gConfig (dựng lại chuỗi UnlockHotkey từ checkbox + phím)
PullGui() {
    global gMainGui, gConfig
    simple := ["Title","Subtitle","LogoPath","Progress","BlockKeyboard","BlockMouse",
               "MuteSpeakers","HideCursor","PreventSleep","ExcludeFromCapture",
               "HideTaskbar","DdcBrightness","PureBlack","AutoProgress",
               "AutoRestoreMinutes","TechIdleSeconds"]
    for k in simple
        gConfig[k] := gMainGui[k].Value

    mods := ""
    if (gMainGui["UkCtrl"].Value)
        mods .= "^"
    if (gMainGui["UkAlt"].Value)
        mods .= "!"
    if (gMainGui["UkShift"].Value)
        mods .= "+"
    key := gMainGui["UkKey"].Text
    token := (StrLen(key) = 1) ? StrLower(key) : key
    gConfig["UnlockHotkey"] := mods token
    cnt := gMainGui["UkCount"].Text
    gConfig["PressCount"] := (cnt = "") ? "5" : cnt
}

RefreshLog() {
    global gMainGui, LOG_FILE
    if !gMainGui
        return
    try {
        if FileExist(LOG_FILE) {
            lines := StrSplit(FileRead(LOG_FILE, "UTF-8"), "`n")
            start := Max(1, lines.Length - 12), out := ""
            Loop lines.Length - start + 1
                out .= lines[start + A_Index - 1] "`n"
            gMainGui["LogBox"].Value := out
        }
    }
}

;============================================================================
;  BẬT / TẮT
;============================================================================
TogglePower() {
    global gActive
    if gActive
        Deactivate("nút")
    else
        Activate()
}

Activate() {
    global gActive, gConfig, gMainGui, gActivateTick, gLastInjectedTick
    global gDownMods, gUnlockCount, gBlockedCount, gAutoProg
    global ES_CONTINUOUS, ES_SYSTEM_REQUIRED, ES_DISPLAY_REQUIRED
    if gActive
        return
    PullGui()
    SaveConfig()
    UpdateHotkeyLabel()

    if !ParseHotkey(gConfig["UnlockHotkey"]) {
        MsgBox("Phím mở khóa không hợp lệ: " gConfig["UnlockHotkey"], "Lỗi", "Icon!")
        return
    }
    if !A_IsAdmin
        Log("CẢNH BÁO: chưa chạy admin -> có thể không khóa được phím/chuột toàn hệ thống.")

    gDownMods := Map(), gUnlockCount := 0, gBlockedCount := 0, gAutoProg := 5

    gActive := true
    gActivateTick := A_TickCount, gLastInjectedTick := A_TickCount

    ShowOverlay()
    InstallHooks()
    if On("PreventSleep")
        DllCall("SetThreadExecutionState", "uint", ES_CONTINUOUS | ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED)
    if On("HideTaskbar")
        ToggleTaskbar(false)
    if On("MuteSpeakers")
        MuteOn()
    if On("HideCursor")
        HideCursors()
    if On("DdcBrightness")
        DdcDim()
    if On("AutoProgress")
        SetTimer(AutoProgressTick, 2500)

    SetTimer(SafetyTick, 1000)
    gMainGui.Minimize()
    UpdateChips()
    Log("BẬT màn bảo trì. Hotkey=" gConfig["UnlockHotkey"] " x" gConfig["PressCount"] " (mở 2 phía)")
}

Deactivate(reason := "hotkey") {
    global gActive, gConfig, gMainGui, ES_CONTINUOUS
    if !gActive
        return
    gActive := false
    SetTimer(SafetyTick, 0)
    SetTimer(AutoProgressTick, 0)
    RemoveHooks()
    HideOverlay()
    DllCall("SetThreadExecutionState", "uint", ES_CONTINUOUS)
    ToggleTaskbar(true)
    MuteOff()
    RestoreCursors()
    DdcRestore()
    try gMainGui.Restore()
    UpdateChips()
    Log("TẮT màn bảo trì (" reason ").")
}

; Xem thử overlay 3 giây rồi tự tắt (không khóa phím/chuột)
PreviewOverlay() {
    global gActive
    if gActive
        return
    PullGui()
    ShowOverlay()
    SetTimer(() => HideOverlay(), -3000)
}

; Áp dụng lại nội dung màn đen khi ĐANG bật (không mở khóa)
ApplyLive() {
    global gActive
    if !gActive {
        MsgBox("Chỉ dùng khi màn đen đang bật.", "Áp dụng", "Iconi")
        return
    }
    PullGui()
    HideOverlay()
    ShowOverlay()
    Log("Đã áp dụng lại nội dung màn đen.")
}

RingBell() {
    Loop 2 {
        SoundBeep(880, 180)
        Sleep(90)
    }
}

;============================================================================
;  LỚP PHỦ
;============================================================================
ShowOverlay() {
    global gOverlay, gConfig, gProgCtrl, gProgText, gAutoProg
    global WS_EX_LAYERED, WS_EX_TRANSPARENT, WS_EX_TOOLWINDOW, GWL_EXSTYLE
    global LWA_ALPHA, WDA_EXCLUDEFROMCAPTURE

    ov := Gui("-Caption +AlwaysOnTop +ToolWindow -DPIScale")
    ov.BackColor := "000000"
    ov.MarginX := 0, ov.MarginY := 0
    gProgCtrl := 0, gProgText := 0

    vx := DllCall("GetSystemMetrics", "int", 76, "int")
    vy := DllCall("GetSystemMetrics", "int", 77, "int")
    vw := DllCall("GetSystemMetrics", "int", 78, "int")
    vh := DllCall("GetSystemMetrics", "int", 79, "int")
    cx := vw // 2

    if !On("PureBlack") {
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

        prog := On("AutoProgress") ? gAutoProg : (gConfig["Progress"] + 0)
        if (prog > 0) {
            pbw := 520, pbx := cx - pbw//2, pby := yPos + 110
            gProgCtrl := ov.Add("Progress", "x" pbx " y" pby " w" pbw " h18 cAAD4FF Background333333 Range0-100", prog)
            ov.SetFont("s10 c8A94A6", "Segoe UI")
            gProgText := ov.Add("Text", "x0 y" (pby+26) " w" vw " Center BackgroundTrans", prog "%")
        }
    }
    ; (Không hiển thị gợi ý tổ hợp thoát trên màn đen - sẽ báo khách khi cần)

    ov.Show(Format("x{} y{} w{} h{} NoActivate", vx, vy, vw, vh))
    hwnd := ov.Hwnd
    gOverlay := ov

    ex := DllCall("GetWindowLongPtr", "ptr", hwnd, "int", GWL_EXSTYLE, "ptr")
    ex := ex | WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOOLWINDOW
    DllCall("SetWindowLongPtr", "ptr", hwnd, "int", GWL_EXSTYLE, "ptr", ex)
    DllCall("SetLayeredWindowAttributes", "ptr", hwnd, "uint", 0, "uchar", 255, "uint", LWA_ALPHA)

    if On("ExcludeFromCapture") {
        ok := DllCall("user32\SetWindowDisplayAffinity", "ptr", hwnd, "uint", WDA_EXCLUDEFROMCAPTURE, "int")
        if !ok
            Log("Chú ý: WDA thất bại (cần Windows 10 2004+). Màn đen sẽ hiện cả phía remote.")
    }
    DllCall("SetWindowPos", "ptr", hwnd, "ptr", -1, "int", 0, "int", 0, "int", 0, "int", 0, "uint", 0x53)
}

HideOverlay() {
    global gOverlay, gProgCtrl, gProgText
    if gOverlay {
        try gOverlay.Destroy()
        gOverlay := 0
    }
    gProgCtrl := 0, gProgText := 0
}

AutoProgressTick() {
    global gActive, gAutoProg, gProgCtrl, gProgText
    if !gActive
        return
    if (gAutoProg < 99)
        gAutoProg += 1
    try {
        if gProgCtrl
            gProgCtrl.Value := gAutoProg
        if gProgText
            gProgText.Value := gAutoProg "%"
    }
}

ToggleTaskbar(show) {
    try {
        if WinExist("ahk_class Shell_TrayWnd")
            show ? WinShow("ahk_class Shell_TrayWnd") : WinHide("ahk_class Shell_TrayWnd")
    }
}

;============================================================================
;  TẮT LOA / ẨN TRỎ / DDC
;============================================================================
MuteOn() {
    global gPrevMute
    try {
        gPrevMute := SoundGetMute()
        SoundSetMute(true)
    }
}
MuteOff() {
    global gPrevMute
    try SoundSetMute(gPrevMute ? true : false)
}

HideCursors() {
    global gCursorsHidden
    try {
        andMask := Buffer(128, 0xFF)
        xorMask := Buffer(128, 0x00)
        hBlank := DllCall("CreateCursor", "ptr", 0, "int", 0, "int", 0, "int", 32, "int", 32,
                          "ptr", andMask, "ptr", xorMask, "ptr")
        if hBlank {
            for id in [32512,32513,32514,32515,32516,32631,32642,32643,32644,32645,32646,32648,32649,32650,32651]
                DllCall("SetSystemCursor", "ptr", DllCall("CopyIcon", "ptr", hBlank, "ptr"), "uint", id)
            DllCall("DestroyCursor", "ptr", hBlank)
            gCursorsHidden := true
        }
    }
}
RestoreCursors() {
    global gCursorsHidden
    if gCursorsHidden {
        try DllCall("SystemParametersInfo", "uint", 0x0057, "uint", 0, "ptr", 0, "uint", 0)
        gCursorsHidden := false
    }
}

; Hạ đèn nền màn hình chính về mức thấp nhất qua DDC-CI (best-effort)
DdcDim() {
    global gDdcApplied, gDdcMon, gDdcSaved
    try {
        hMon := DllCall("MonitorFromPoint", "int64", 0, "uint", 2, "ptr")   ; primary
        num := 0
        if !DllCall("Dxva2\GetNumberOfPhysicalMonitorsFromHMONITOR", "ptr", hMon, "uint*", &num) || num < 1 {
            Log("DDC-CI: màn hình không hỗ trợ.")
            return
        }
        buf := Buffer(num * (A_PtrSize + 256), 0)
        if !DllCall("Dxva2\GetPhysicalMonitorsFromHMONITOR", "ptr", hMon, "uint", num, "ptr", buf) {
            Log("DDC-CI: không lấy được monitor.")
            return
        }
        hPhys := NumGet(buf, 0, "ptr")
        minB := 0, curB := 0, maxB := 0
        if DllCall("Dxva2\GetMonitorBrightness", "ptr", hPhys, "uint*", &minB, "uint*", &curB, "uint*", &maxB) {
            gDdcSaved := curB
            DllCall("Dxva2\SetMonitorBrightness", "ptr", hPhys, "uint", minB)
            gDdcMon := hPhys, gDdcApplied := true
        } else {
            DllCall("Dxva2\DestroyPhysicalMonitor", "ptr", hPhys)
            Log("DDC-CI: màn hình không cho chỉnh độ sáng.")
        }
    } catch as e {
        Log("DDC-CI lỗi: " e.Message)
    }
}
DdcRestore() {
    global gDdcApplied, gDdcMon, gDdcSaved
    if gDdcApplied {
        try {
            DllCall("Dxva2\SetMonitorBrightness", "ptr", gDdcMon, "uint", gDdcSaved)
            DllCall("Dxva2\DestroyPhysicalMonitor", "ptr", gDdcMon)
        }
        gDdcApplied := false, gDdcMon := 0
    }
}

;============================================================================
;  HOOK BÀN PHÍM / CHUỘT
;============================================================================
InstallHooks() {
    global gKbHook, gMouseHook, gKbCB, gMouseCB, gBlockKb, gBlockMouse
    global WH_KEYBOARD_LL, WH_MOUSE_LL
    hMod := DllCall("GetModuleHandle", "ptr", 0, "ptr")
    gBlockKb := On("BlockKeyboard")
    gBlockMouse := On("BlockMouse")

    ; LUÔN gắn hook bàn phím (cần để nhận tổ hợp mở khóa cả 2 phía)
    gKbCB := CallbackCreate(KbProc, "Fast", 3)
    gKbHook := DllCall("SetWindowsHookEx", "int", WH_KEYBOARD_LL, "ptr", gKbCB, "ptr", hMod, "uint", 0, "ptr")
    if gBlockMouse {
        gMouseCB := CallbackCreate(MouseProc, "Fast", 3)
        gMouseHook := DllCall("SetWindowsHookEx", "int", WH_MOUSE_LL, "ptr", gMouseCB, "ptr", hMod, "uint", 0, "ptr")
    }
}

RemoveHooks() {
    global gKbHook, gMouseHook, gKbCB, gMouseCB
    if gKbHook
        DllCall("UnhookWindowsHookEx", "ptr", gKbHook), gKbHook := 0
    if gMouseHook
        DllCall("UnhookWindowsHookEx", "ptr", gMouseHook), gMouseHook := 0
    if gKbCB
        CallbackFree(gKbCB), gKbCB := 0
    if gMouseCB
        CallbackFree(gMouseCB), gMouseCB := 0
}

KbProc(nCode, wParam, lParam) {
    global gActive, gBlockKb, gBlockedCount, LLKHF_INJECTED, gLastInjectedTick, gDownMods, gMainVK
    if (nCode >= 0 && gActive) {
        vk       := NumGet(lParam + 0, "uint")
        flags    := NumGet(lParam + 8, "uint")
        injected := flags & LLKHF_INJECTED
        isDown   := (wParam = 0x100 || wParam = 0x104)
        isUp     := (wParam = 0x101 || wParam = 0x105)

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

        if (!injected && gBlockKb) {
            gBlockedCount += 1
            return 1
        }
    }
    return DllCall("CallNextHookEx", "ptr", 0, "int", nCode, "ptr", wParam, "ptr", lParam, "ptr")
}

MouseProc(nCode, wParam, lParam) {
    global gActive, gBlockMouse, gBlockedCount, LLMHF_INJECTED, gLastInjectedTick
    if (nCode >= 0 && gActive) {
        flags := NumGet(lParam + 12, "uint")
        if (flags & LLMHF_INJECTED)
            gLastInjectedTick := A_TickCount
        else if gBlockMouse {
            gBlockedCount += 1
            return 1
        }
    }
    return DllCall("CallNextHookEx", "ptr", 0, "int", nCode, "ptr", wParam, "ptr", lParam, "ptr")
}

ModType(vk) {
    switch vk {
        case 0x11, 0xA2, 0xA3: return "ctrl"
        case 0x12, 0xA4, 0xA5: return "alt"
        case 0x10, 0xA0, 0xA1: return "shift"
        case 0x5B, 0x5C:       return "win"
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
    return (!gReqCtrl || HeldCtrl()) && (!gReqAlt || HeldAlt())
        && (!gReqShift || HeldShift()) && (!gReqWin || HeldWin())
}

;============================================================================
;  MỞ KHÓA + AN TOÀN
;============================================================================
CheckUnlock() {
    global gUnlockCount, gConfig
    gUnlockCount += 1
    SetTimer(ResetUnlockCount, -2000)
    need := gConfig["PressCount"] + 0
    if (need < 1)
        need := 1
    if (gUnlockCount >= need) {
        gUnlockCount := 0
        SetTimer(DoUnlock, -1)
    }
}
DoUnlock() {
    Deactivate("tổ hợp mở khóa")
}
ResetUnlockCount() {
    global gUnlockCount
    gUnlockCount := 0
}

ParseHotkey(hk) {
    global gReqCtrl, gReqAlt, gReqShift, gReqWin, gMainVK
    gReqCtrl := gReqAlt := gReqShift := gReqWin := false
    hk := Trim(hk), i := 1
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
    vk := KeyNameToVK(SubStr(hk, i))
    if (vk = 0)
        return false
    gMainVK := vk
    return true
}

KeyNameToVK(key) {
    key := Trim(key)
    if (key = "")
        return 0
    if RegExMatch(key, "i)^F(\d{1,2})$", &m) {
        n := m[1] + 0
        return (n >= 1 && n <= 24) ? 0x70 + (n - 1) : 0
    }
    if (StrLen(key) = 1) {
        ch := Ord(StrUpper(key))
        if ((ch >= 0x41 && ch <= 0x5A) || (ch >= 0x30 && ch <= 0x39))
            return ch
    }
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

SafetyTick() {
    global gActive, gConfig, gActivateTick, gLastInjectedTick, gOverlay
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
    if gOverlay
        DllCall("SetWindowPos", "ptr", gOverlay.Hwnd, "ptr", -1, "int", 0, "int", 0, "int", 0, "int", 0, "uint", 0x53)
}

;============================================================================
;  THOÁT AN TOÀN
;============================================================================
OnAppExit(*) {
    global gActive
    if gActive
        Deactivate("thoát ứng dụng")
    ExitApp()
}

ExitHandler(*) {
    global gActive, ES_CONTINUOUS
    try RemoveHooks()
    try HideOverlay()
    try ToggleTaskbar(true)
    try MuteOff()
    try RestoreCursors()
    try DdcRestore()
    try DllCall("SetThreadExecutionState", "uint", ES_CONTINUOUS)
    return 0
}

ErrHandler(err, mode) {
    global gActive
    if gActive
        try Deactivate("lỗi: " err.Message)
    Log("LỖI: " err.Message)
    return false
}
