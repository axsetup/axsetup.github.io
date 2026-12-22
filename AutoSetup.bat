<# : AutoSetup (single file: batch + PowerShell)
@echo off
set "APP_SELF=%~f0"
powershell -NoProfile -STA -ExecutionPolicy Bypass -Command "& ([ScriptBlock]::Create([IO.File]::ReadAllText($env:APP_SELF, [Text.Encoding]::UTF8)))"
if not errorlevel 77 pause
exit /b
#>
$Version        = '12-23 v5'
Write-Host "AutoSetup $Version - 시작합니다. 잘 끝나면 이 창은 저절로 닫힙니다."
# ================= 설정 (필요하면 여기만 고치세요) =================
$PasswordPrefix = 'Axedu'
$DateFormat     = 'MMdd'      # 12월 21일 -> 1221  (261221 형식이면 'yyMMdd')
$PasswordSuffix = '!'
$LessonFolder   = 'DS_보직장_교육_강의자료'   # 이 이름으로 시작하는 폴더를 문서·바탕화면·다운로드 등에서 찾음
# ==================================================================

Add-Type -AssemblyName System.Windows.Forms, System.Drawing, UIAutomationClient, UIAutomationTypes
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Text;
using System.Runtime.InteropServices;
public static class Win {
    delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr l);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
    [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h, int x, int y, int w, int t, bool r);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint cmd);
    [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr h, uint flags);
    [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
    [StructLayout(LayoutKind.Sequential)] struct RECT { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
    public static bool IsAt(IntPtr h, int x, int y, int w, int t) {
        RECT r; if (!GetWindowRect(h, out r)) return false;
        return Math.Abs(r.Left - x) < 30 && Math.Abs(r.Top - y) < 30
            && Math.Abs(r.Right - r.Left - w) < 60 && Math.Abs(r.Bottom - r.Top - t) < 60;
    }
    // 크롬 창에 딸린 안내 팝업(탭 그룹 저장 안내 등)을 수락하지 않고 닫기만 함. 주소 말풍선처럼 작은 것은 둠
    public static int ClosePopups(IntPtr main) {
        int n = 0;
        EnumWindows(delegate (IntPtr h, IntPtr l) {
            var s = new StringBuilder(64); GetClassName(h, s, 64);
            RECT r;
            if (h != main && IsWindowVisible(h) && s.ToString().StartsWith("Chrome_WidgetWin_")
                && GetWindow(h, 4) != IntPtr.Zero && GetAncestor(h, 3) == main
                && GetWindowRect(h, out r) && r.Right - r.Left >= 200 && r.Bottom - r.Top >= 80) {
                PostMessage(h, 0x0010, IntPtr.Zero, IntPtr.Zero); n++;
            }
            return true;
        }, IntPtr.Zero);
        return n;
    }
    public static List<IntPtr> ChromeWindows() {
        var list = new List<IntPtr>();
        EnumWindows(delegate (IntPtr h, IntPtr l) {
            var s = new StringBuilder(64); GetClassName(h, s, 64);
            if (IsWindowVisible(h) && GetWindow(h, 4) == IntPtr.Zero && s.ToString() == "Chrome_WidgetWin_1") {
                uint pid; GetWindowThreadProcessId(h, out pid);
                try { if (System.Diagnostics.Process.GetProcessById((int)pid).ProcessName == "chrome") list.Add(h); } catch { }
            }
            return true;
        }, IntPtr.Zero);
        return list;
    }
}
'@
[void][Win]::SetProcessDPIAware()

function Show-Message([string]$Text) {
    $owner = New-Object System.Windows.Forms.Form -Property @{ TopMost = $true }   # 다른 창 뒤에 숨지 않게
    [void][System.Windows.Forms.MessageBox]::Show($owner, $Text, '교안 띄우기')
    $owner.Dispose()
}
trap { Show-Message "오류로 멈췄습니다:`n$_"; break }

# 교안 폴더의 index.html 찾기. 여러 개면 가장 최근에 고친 것 (맥에서 압축한 한글 이름도 맞도록 Normalize)
function Find-Lesson([string[]]$Roots, [string]$Name) {
    $Roots | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -Unique |
        ForEach-Object { Get-ChildItem -LiteralPath $_ -Directory -Recurse -Depth 4 -ErrorAction SilentlyContinue } |
        Where-Object { $_.Name.Normalize().StartsWith($Name.Normalize()) } |
        ForEach-Object { Get-Item -LiteralPath (Join-Path $_.FullName 'index.html') -ErrorAction SilentlyContinue } |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1 -ExpandProperty FullName
}

$Chrome = $null
foreach ($k in 'HKCU:', 'HKLM:') {
    $v = (Get-ItemProperty "$k\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe" -ErrorAction SilentlyContinue).'(default)'
    if ($v -and (Test-Path -LiteralPath $v)) { $Chrome = $v; break }
}
if (-not $Chrome) { Show-Message '크롬을 찾지 못했습니다.'; return }
Write-Host '1/4 교안 폴더를 찾는 중... (파일이 많으면 조금 걸립니다)'
$Html = Find-Lesson @(
    (Split-Path -Parent $env:APP_SELF)
    [Environment]::GetFolderPath('MyDocuments')
    [Environment]::GetFolderPath('Desktop')
    "$env:USERPROFILE\Documents"
    "$env:USERPROFILE\Desktop"
    "$env:USERPROFILE\Downloads"
    $env:OneDrive
) $LessonFolder
if (-not $Html) { Show-Message "교안 폴더를 찾지 못했습니다: $LessonFolder`n문서, 바탕화면, 다운로드 중 한 곳에 압축을 풀어 두고 다시 실행해 주세요."; return }
Write-Host "    찾음: $Html"

# 크롬에 기록된 구글 아이디 (마지막에 사용한 프로필 우선). 비밀번호 저장소는 읽지 않음
$ProfileDir = 'Default'; $Email = ''
try {
    Add-Type -AssemblyName System.Web.Extensions
    $ser = New-Object System.Web.Script.Serialization.JavaScriptSerializer
    $ser.MaxJsonLength = [int]::MaxValue
    $state = $ser.DeserializeObject([IO.File]::ReadAllText("$env:LOCALAPPDATA\Google\Chrome\User Data\Local State"))
    $cache = $state['profile']['info_cache']
    $names = @($state['profile']['last_used']) + @($cache.Keys)
    foreach ($n in $names) {
        if ($n -and $cache.ContainsKey($n) -and $cache[$n]['user_name']) { $ProfileDir = $n; $Email = $cache[$n]['user_name']; break }
    }
} catch {}

$IdFile = Join-Path (Split-Path -Parent $env:APP_SELF) 'AutoSetup_id.txt'
if ($Email) { Set-Content -LiteralPath $IdFile -Value $Email -Encoding UTF8 }
elseif (Test-Path -LiteralPath $IdFile) { $Email = (Get-Content -LiteralPath $IdFile -Encoding UTF8 -TotalCount 1).Trim() }

# 새로 뜬 크롬 창의 핸들을 돌려줌
function Open-ChromeWindow([string]$Argument) {
    $before = [Win]::ChromeWindows()
    Start-Process -FilePath $Chrome -ArgumentList "--profile-directory=`"$ProfileDir`"", $Argument
    for ($i = 0; $i -lt 150; $i++) {
        Start-Sleep -Milliseconds 200
        foreach ($h in [Win]::ChromeWindows()) { if (-not $before.Contains($h)) { return $h } }
    }
    return [IntPtr]::Zero
}

function ConvertTo-SendKeys([string]$s) { return ($s -replace '[+^%~(){}\[\]]', '{$0}') }

# 창 안에 구글 로그인 주소가 떠 있는지 (다른 곳에 비밀번호를 입력하지 않기 위한 확인)
function Test-GoogleLoginUrl($Window) {
    $cond = New-Object System.Windows.Automation.PropertyCondition(
        [System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::Edit)
    foreach ($e in $Window.FindAll([System.Windows.Automation.TreeScope]::Descendants, $cond)) {
        $p = $null
        if ($e.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$p)) {
            if ($p.Current.Value -match '^(https://)?accounts\.google\.com/') { return $true }
        }
    }
    return $false
}

function Invoke-GeminiLogin($h, [string]$Id, [string]$Password) {
    $typedId = $false; $clickedNext = $false; $closed = 0
    $AE = [System.Windows.Automation.AutomationElement]
    $isPw = New-Object System.Windows.Automation.PropertyCondition($AE::IsPasswordProperty, $true)
    $isId = New-Object System.Windows.Automation.PropertyCondition($AE::AutomationIdProperty, 'identifierId')
    $deadline = (Get-Date).AddSeconds(180)
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 700
        try {
            if ($closed -lt 20) {
                $n = [Win]::ClosePopups($h)
                if ($n) { $closed += $n; Write-Host '    크롬 안내 팝업을 닫았습니다.'; continue }
            }
            if ([Win]::GetForegroundWindow() -ne $h) { [System.Windows.Forms.SendKeys]::SendWait('%'); [void][Win]::SetForegroundWindow($h); continue }
            $win = [System.Windows.Automation.AutomationElement]::FromHandle($h)
            if ($win.Current.Name -match 'Gemini' -and -not (Test-GoogleLoginUrl $win)) { return '이미 로그인되어 있어 제미나이를 열었습니다.' }
            if (-not (Test-GoogleLoginUrl $win)) { continue }
            # 팝업 때문에 커서가 빠져 있으면 보이는 입력 칸에 다시 놓음 (아이디 칸이 먼저)
            $f = $AE::FocusedElement
            if (-not $f.Current.IsPassword -and $f.Current.AutomationId -ne 'identifierId') {
                $box = $win.FindFirst('Descendants', $isId)
                if (-not $box -or $box.Current.IsOffscreen) { $box = $win.FindFirst('Descendants', $isPw) }
                elseif ($typedId) { $box = $null }
                if ($box -and -not $box.Current.IsOffscreen) { $box.SetFocus(); Start-Sleep -Milliseconds 200; $f = $AE::FocusedElement }
            }
            # 치기 직전에 앞 창과 구글 주소를 다시 확인 (끼어든 다른 창에 입력하지 않게)
            if ([Win]::GetForegroundWindow() -ne $h -or -not (Test-GoogleLoginUrl $win) -or $AE::FocusedElement -ne $f) { continue }
            if ($f.Current.IsPassword) {
                [System.Windows.Forms.SendKeys]::SendWait('^a' + (ConvertTo-SendKeys $Password) + '{ENTER}')
                return '비밀번호를 입력했습니다. 화면을 확인해 주세요.'
            }
            # "본인 인증 - 계속하려면 다시 로그인하세요" 화면: 다음 버튼 누르기 (한 번만)
            if (-not $clickedNext -and $win.FindFirst('Descendants', (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::AutomationIdProperty, 'headingText'))).Current.Name -match '본인 인증|Verify') {
                $next = $win.FindFirst('Descendants', (New-Object System.Windows.Automation.OrCondition(
                    (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, '다음')),
                    (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, 'Next')))))
                if ($next) { $next.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); $clickedNext = $true; continue }
            }
            if (-not $typedId -and $f.Current.AutomationId -eq 'identifierId') {
                [System.Windows.Forms.SendKeys]::SendWait('^a' + (ConvertTo-SendKeys $Id) + '{ENTER}')
                $typedId = $true
            }
        } catch {}
    }
    return '비밀번호 칸을 찾지 못했습니다. 열린 창에서 직접 로그인해 주세요.'
}

# 왼쪽 = 교안, 오른쪽 = 제미나이 (주 모니터 기준, 모니터가 2대 이상이면 양 끝 화면)
$screens = @([System.Windows.Forms.Screen]::AllScreens | Sort-Object { $_.Bounds.X })
if ($screens.Count -ge 2) { $left = $screens[0].WorkingArea; $right = $screens[-1].WorkingArea }
else {
    $a = $screens[0].WorkingArea; $w = [int]($a.Width / 2)
    $left  = New-Object System.Drawing.Rectangle($a.X, $a.Y, $w, $a.Height)
    $right = New-Object System.Drawing.Rectangle(($a.X + $w), $a.Y, ($a.Width - $w), $a.Height)
}
function Set-WindowArea($h, $r) {
    # 크롬이 새 창을 예전 자리로 되돌리기도 해서, 연달아 세 번 제자리일 때까지 다시 놓음 (최대 약 5초)
    $ok = 0
    for ($i = 0; $i -lt 20 -and $ok -lt 3; $i++) {
        if ([Win]::IsAt($h, $r.X, $r.Y, $r.Width, $r.Height)) { $ok++ }
        else {
            $ok = 0
            [void][Win]::ShowWindow($h, 9)
            [void][Win]::MoveWindow($h, $r.X, $r.Y, $r.Width, $r.Height, $true)
        }
        Start-Sleep -Milliseconds 250
    }
    if ($ok -lt 3) { Write-Host '    창을 제자리에 놓지 못했습니다.' }
}

Write-Host '2/4 교안 창을 여는 중...'
$slides = Open-ChromeWindow ('--app=' + ([Uri]$Html).AbsoluteUri)
if ($slides -eq [IntPtr]::Zero) { Show-Message '교안 창을 열지 못했습니다.'; return }
Set-WindowArea $slides $left

Write-Host "3/4 제미나이 창을 여는 중... (구글 아이디: $(if ($Email) { $Email } else { '없음 - 직접 입력' }))"
$url = 'https://accounts.google.com/AccountChooser?continue=' + [Uri]::EscapeDataString('https://gemini.google.com/app')
if ($Email) { $url += '&Email=' + [Uri]::EscapeDataString($Email) }
$gemini = Open-ChromeWindow "--new-window `"$url`""
if ($gemini -eq [IntPtr]::Zero) { Show-Message '제미나이 창을 열지 못했습니다.'; return }
Set-WindowArea $gemini $right
Set-WindowArea $slides $left
[void][Win]::SetForegroundWindow($gemini)

Write-Host '4/4 로그인하는 중... 보안 문자가 나오면 직접 입력해 주세요. (최대 3분)'
$message = Invoke-GeminiLogin $gemini $Email ($PasswordPrefix + (Get-Date).ToString($DateFormat) + $PasswordSuffix)
if ($message -match '못했') { Show-Message $message; return }
exit 77   # 끝까지 성공했다는 표시. 이 값이 아니면 창을 닫지 않고 남겨 둠
