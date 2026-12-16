/*
    SwitchBambu.Theme.cs - how SwitchBambu's windows and tray menu look.

    This file only DRAWS things: colours, rounded buttons, a text box, a
    checkbox, the dialog window and the tray menu. It does not read or write
    any file and has no network code. Everything that touches your files is
    in SwitchBambu.Core.ps1.

    Why C#? Windows Forms can only draw custom buttons and menus from a
    class, and PowerShell 5 cannot define those classes reliably. So
    SwitchBambu.UI.ps1 hands this source file to Windows' built-in C#
    compiler (PowerShell's Add-Type) each time SwitchBambu starts. No
    compiled program is shipped or downloaded. If compiling fails for any
    reason, SwitchBambu falls back to plain Windows dialogs and keeps working.

    Written for the C# 5 compiler that comes with Windows, so it avoids
    newer syntax such as $"..." strings and "?.".
*/

using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace SwitchBambuUI
{
    // -----------------------------------------------------------------------
    // Colours, fonts and sizes: the SwitchBambu dark design line.
    // -----------------------------------------------------------------------
    public static class Theme
    {
        public static readonly Color Base           = Hex("#141923"); // deep background
        public static readonly Color Surface        = Hex("#22262B"); // dialogs and menus
        public static readonly Color Border         = Hex("#343A40"); // outlines and dividers
        public static readonly Color Accent         = Hex("#00E676"); // primary buttons, focus, active
        public static readonly Color AccentHover    = Hex("#00C853");
        public static readonly Color OnAccent       = Hex("#141923"); // text on green buttons
        public static readonly Color Secondary      = Hex("#2B3036"); // Cancel / Back buttons
        public static readonly Color SecondaryHover = Hex("#353B43");
        public static readonly Color InputBack      = Hex("#181C22");
        public static readonly Color RowHover       = Hex("#2C323A");
        public static readonly Color Text           = Hex("#FFFFFF");
        public static readonly Color TextSecondary  = Hex("#CBD5E1");
        public static readonly Color TextMuted      = Hex("#8A94A6");
        // The active profile's row: the accent at 12% over the menu surface.
        public static readonly Color RowActive      = Blend(Surface, Accent, 0.12);

        // 1.0 at 100% display scaling, 1.5 at 150%, and so on.
        public static float Scale = 1f;

        // Set by SwitchBambu.UI.ps1 from assets\icons\app.ico.
        public static Image Logo;
        public static Icon WindowIcon;

        static string body, bodyStrong, heading, icons;

        public static void Init()
        {
            Native.MakeDpiAware();
            Native.UseUpHiddenStart();
            using (Graphics g = Graphics.FromHwnd(IntPtr.Zero)) { Scale = g.DpiX / 96f; }
            body       = PickFont("Segoe UI Variable Text", "Segoe UI", "Inter");
            bodyStrong = PickFont("Segoe UI Variable Text Semibold", "Segoe UI Semibold", "Segoe UI", "Inter");
            heading    = PickFont("Segoe UI Variable Display", "Segoe UI", "Inter");
            icons      = PickFont("Segoe Fluent Icons", "Segoe MDL2 Assets");
        }

        public static int S(float v) { return (int)Math.Round(v * Scale); }

        // Fonts are sized in pixels (at 100% scaling) so the layout is predictable.
        public static Font Body(float px)     { return new Font(body ?? "Segoe UI", px * Scale, FontStyle.Regular, GraphicsUnit.Pixel); }
        public static Font Strong(float px)   { return new Font(bodyStrong ?? "Segoe UI", px * Scale, FontStyle.Regular, GraphicsUnit.Pixel); }
        public static Font Bold(float px)     { return new Font(body ?? "Segoe UI", px * Scale, FontStyle.Bold, GraphicsUnit.Pixel); }
        public static Font Heading(float px)  { return new Font(heading ?? "Segoe UI", px * Scale, FontStyle.Bold, GraphicsUnit.Pixel); }
        public static Font IconFont(float px) { return icons == null ? null : new Font(icons, px * Scale, FontStyle.Regular, GraphicsUnit.Pixel); }

        static string PickFont(params string[] names)
        {
            using (InstalledFontCollection installed = new InstalledFontCollection())
            {
                foreach (string name in names)
                    foreach (FontFamily f in installed.Families)
                        if (string.Equals(f.Name, name, StringComparison.OrdinalIgnoreCase)) return f.Name;
            }
            return null;
        }

        static Color Hex(string h) { return ColorTranslator.FromHtml(h); }

        public static Color Blend(Color under, Color over, double amount)
        {
            return Color.FromArgb(
                (int)Math.Round(under.R + (over.R - under.R) * amount),
                (int)Math.Round(under.G + (over.G - under.G) * amount),
                (int)Math.Round(under.B + (over.B - under.B) * amount));
        }

        public static GraphicsPath Rounded(RectangleF r, float radius)
        {
            float d = Math.Min(radius * 2, Math.Min(r.Width, r.Height));
            GraphicsPath p = new GraphicsPath();
            p.AddArc(r.X, r.Y, d, d, 180, 90);
            p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }

        public static void DrawCheckMark(Graphics g, RectangleF box, Color color, float width)
        {
            using (Pen pen = new Pen(color, width))
            {
                pen.StartCap = LineCap.Round; pen.EndCap = LineCap.Round; pen.LineJoin = LineJoin.Round;
                g.DrawLines(pen, new PointF[] {
                    new PointF(box.X + box.Width * 0.22f, box.Y + box.Height * 0.52f),
                    new PointF(box.X + box.Width * 0.42f, box.Y + box.Height * 0.72f),
                    new PointF(box.X + box.Width * 0.78f, box.Y + box.Height * 0.30f) });
            }
        }
    }

    // -----------------------------------------------------------------------
    // Windows calls for the dark title bar, rounded corners and sharp text
    // on scaled displays. They only change how windows look.
    // -----------------------------------------------------------------------
    public static class Native
    {
        [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);
        [DllImport("user32.dll")] static extern bool SetProcessDPIAware();

        const int DWMWA_USE_IMMERSIVE_DARK_MODE_OLD = 19;  // Windows 10 before 20H1
        const int DWMWA_USE_IMMERSIVE_DARK_MODE     = 20;
        const int DWMWA_WINDOW_CORNER_PREFERENCE    = 33;  // Windows 11
        const int DWMWA_BORDER_COLOR                = 34;  // Windows 11
        const int DWMWA_CAPTION_COLOR               = 35;  // Windows 11
        const int DWMWA_TEXT_COLOR                  = 36;  // Windows 11
        const int DWMWCP_ROUND = 2, DWMWCP_ROUNDSMALL = 3;

        public static void MakeDpiAware() { try { SetProcessDPIAware(); } catch { } }

        // When a program is started "hidden" (as Check for updates starts the
        // installer, so no black console window flashes up), Windows hides the
        // first ordinary window the program shows, even a dialog that should be
        // seen. If SwitchBambu was started that way, it first shows and hides one
        // window that is hidden anyway, which uses that up, so every SwitchBambu
        // window after it appears normally.
        [StructLayout(LayoutKind.Sequential)]
        struct STARTUPINFO
        {
            public int cb; public IntPtr lpReserved, lpDesktop, lpTitle;   // pointers: Windows owns that text
            public int dwX, dwY, dwXSize, dwYSize, dwXCountChars, dwYCountChars, dwFillAttribute, dwFlags;
            public short wShowWindow, cbReserved2; public IntPtr lpReserved2, hStdInput, hStdOutput, hStdError;
        }
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern void GetStartupInfo(ref STARTUPINFO info);
        const int STARTF_USESHOWWINDOW = 1, SW_HIDE = 0;

        public static void UseUpHiddenStart()
        {
            try
            {
                STARTUPINFO info = new STARTUPINFO();
                info.cb = Marshal.SizeOf(typeof(STARTUPINFO));
                GetStartupInfo(ref info);
                if ((info.dwFlags & STARTF_USESHOWWINDOW) == 0 || info.wShowWindow != SW_HIDE) return;
                using (Form f = new Form())
                {
                    // An ordinary, unowned window with a title bar, as Windows requires.
                    // It is shown hidden (that is the point), off screen and see-through.
                    f.StartPosition = FormStartPosition.Manual;
                    f.Location = new Point(-32000, -32000);
                    f.Size = new Size(120, 40);
                    f.Opacity = 0;
                    f.Show();
                    f.Hide();
                }
            }
            catch { }
        }

        static int Set(IntPtr h, int attribute, int value)
        {
            try { return DwmSetWindowAttribute(h, attribute, ref value, 4); } catch { return -1; }
        }

        static int ColorRef(Color c) { return c.R | (c.G << 8) | (c.B << 16); }

        // Dark title bar in the dialog colour, with rounded corners on Windows 11.
        // Older Windows versions ignore what they do not support.
        public static void StyleWindow(IntPtr h)
        {
            if (Set(h, DWMWA_USE_IMMERSIVE_DARK_MODE, 1) != 0) Set(h, DWMWA_USE_IMMERSIVE_DARK_MODE_OLD, 1);
            Set(h, DWMWA_CAPTION_COLOR, ColorRef(Theme.Surface));
            Set(h, DWMWA_TEXT_COLOR, ColorRef(Theme.Text));
            Set(h, DWMWA_BORDER_COLOR, ColorRef(Theme.Border));
            Set(h, DWMWA_WINDOW_CORNER_PREFERENCE, DWMWCP_ROUND);
        }

        // Rounded corners and a matching border for the tray menu (Windows 11).
        public static void StylePopup(IntPtr h)
        {
            Set(h, DWMWA_WINDOW_CORNER_PREFERENCE, DWMWCP_ROUND);
            Set(h, DWMWA_BORDER_COLOR, ColorRef(Theme.Border));
        }
    }

    // -----------------------------------------------------------------------
    // Buttons: green primary (Install, Save, Close & Switch) or dark secondary.
    // -----------------------------------------------------------------------
    public class SbButton : Button
    {
        public bool Primary;
        bool hover, pressed;

        public SbButton()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint |
                     ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            FlatStyle = FlatStyle.Flat;
            FlatAppearance.BorderSize = 0;
            Cursor = Cursors.Hand;
        }

        protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { hover = false; pressed = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnMouseDown(MouseEventArgs e) { pressed = true; Invalidate(); base.OnMouseDown(e); }
        protected override void OnMouseUp(MouseEventArgs e) { pressed = false; Invalidate(); base.OnMouseUp(e); }
        protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
        protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(Parent != null ? Parent.BackColor : Theme.Surface);
            g.SmoothingMode = SmoothingMode.AntiAlias;

            bool lit = hover || pressed;
            Color fill = Primary ? (lit ? Theme.AccentHover : Theme.Accent)
                                 : (lit ? Theme.SecondaryHover : Theme.Secondary);
            Color edge = Primary ? fill : Theme.Border;
            bool focusRing = Focused && ShowFocusCues;
            if (focusRing) edge = Primary ? Theme.Text : Theme.Accent;

            RectangleF r = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
            using (GraphicsPath path = Theme.Rounded(r, Theme.S(6)))
            using (SolidBrush b = new SolidBrush(fill))
            using (Pen p = new Pen(edge, focusRing ? Theme.S(1.5f) : 1f))
            {
                g.FillPath(b, path);
                g.DrawPath(p, path);
            }
            TextRenderer.DrawText(g, Text, Font, ClientRectangle, Primary ? Theme.OnAccent : Theme.Text, fill,
                TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
        }
    }

    // -----------------------------------------------------------------------
    // Checkbox: green with a dark tick when checked.
    // -----------------------------------------------------------------------
    public class SbCheckBox : CheckBox
    {
        bool hover;

        public SbCheckBox()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint |
                     ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            Cursor = Cursors.Hand;
            ForeColor = Theme.Text;
        }

        protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { hover = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
        protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            Color back = Parent != null ? Parent.BackColor : Theme.Surface;
            g.Clear(back);
            g.SmoothingMode = SmoothingMode.AntiAlias;

            float size = Theme.S(18);
            RectangleF box = new RectangleF(0.5f, (Height - size) / 2f, size, size);
            using (GraphicsPath path = Theme.Rounded(box, Theme.S(4)))
            {
                if (Checked)
                {
                    using (SolidBrush b = new SolidBrush(hover ? Theme.AccentHover : Theme.Accent)) g.FillPath(b, path);
                    Theme.DrawCheckMark(g, box, Theme.OnAccent, Theme.S(2));
                }
                else
                {
                    using (SolidBrush b = new SolidBrush(Theme.InputBack)) g.FillPath(b, path);
                    using (Pen p = new Pen(Focused || hover ? Theme.Accent : Theme.Border)) g.DrawPath(p, path);
                }
            }
            if (Focused && ShowFocusCues && Checked)
            {
                RectangleF ring = RectangleF.Inflate(box, Theme.S(2), Theme.S(2));
                using (GraphicsPath path = Theme.Rounded(ring, Theme.S(5)))
                using (Pen p = new Pen(Theme.Accent)) g.DrawPath(p, path);
            }
            Rectangle text = new Rectangle((int)size + Theme.S(10), 0, Width - (int)size - Theme.S(10), Height);
            TextRenderer.DrawText(g, Text, Font, text, Enabled ? Theme.Text : Theme.TextMuted, back,
                TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
        }
    }

    // -----------------------------------------------------------------------
    // Text input: a borderless Windows text box inside a rounded frame whose
    // border turns green while you type. Shows grey placeholder text when empty.
    // -----------------------------------------------------------------------
    public class CueTextBox : TextBox
    {
        public string Placeholder = "";

        protected override void WndProc(ref Message m)
        {
            base.WndProc(ref m);
            const int WM_PAINT = 0x000F;
            if (m.Msg == WM_PAINT && Text.Length == 0 && !string.IsNullOrEmpty(Placeholder))
            {
                using (Graphics g = Graphics.FromHwnd(Handle))
                    TextRenderer.DrawText(g, Placeholder, Font, new Point(1, 0), Theme.TextMuted, BackColor, TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix);
            }
        }

        protected override void OnTextChanged(EventArgs e) { base.OnTextChanged(e); Invalidate(); }
    }

    public class SbInput : Control
    {
        public readonly CueTextBox Box = new CueTextBox();

        public SbInput()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint |
                     ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            Box.BorderStyle = BorderStyle.None;
            Box.AutoSize = false;   // so OnLayout can set its height
            Box.BackColor = Theme.InputBack;
            Box.ForeColor = Theme.Text;
            Box.GotFocus += delegate { Invalidate(); };
            Box.LostFocus += delegate { Invalidate(); };
            Controls.Add(Box);
            Cursor = Cursors.IBeam;
        }

        public string Value { get { return Box.Text; } set { Box.Text = value; } }

        protected override void OnFontChanged(EventArgs e) { Box.Font = Font; base.OnFontChanged(e); PerformLayout(); }
        protected override void OnClick(EventArgs e) { Box.Focus(); base.OnClick(e); }

        protected override void OnLayout(LayoutEventArgs e)
        {
            // A little taller than the font, so letters like "g" and "y" are never cut off.
            int pad = Theme.S(12);
            int h = Box.Font.Height + Theme.S(4);
            Box.SetBounds(pad, (Height - h) / 2, Width - pad * 2, h);
            base.OnLayout(e);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(Parent != null ? Parent.BackColor : Theme.Surface);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            RectangleF r = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
            using (GraphicsPath path = Theme.Rounded(r, Theme.S(6)))
            using (SolidBrush b = new SolidBrush(Theme.InputBack))
            using (Pen p = new Pen(Box.Focused ? Theme.Accent : Theme.Border, Box.Focused ? Theme.S(1.5f) : 1f))
            {
                g.FillPath(b, path);
                g.DrawPath(p, path);
            }
        }
    }

    // -----------------------------------------------------------------------
    // The dialog window used for every question SwitchBambu asks.
    //
    //   Compact layout: icon on the left, heading and text, buttons in a footer.
    //   Hero layout:    SB logo on top, centred heading, optional name box and
    //                   checkboxes, then buttons.
    //
    // Fill in the fields, then call Run(). It returns "primary", "secondary"
    // or "closed" (the window's X was clicked).
    // -----------------------------------------------------------------------
    public class SbDialog : Form
    {
        public bool Hero;                  // big centred layout with the logo
        public bool WideButtons;           // full-width primary button (installer style)
        public string Heading = "";
        public string Body = "";
        public string Note;                // small grey text under the body
        public string IconGlyph;           // "!" or "i" in a green ring (compact layout)
        public string InputLabel;          // set to show a name box
        public string InputValue = "";
        public string InputPlaceholder = "";
        public Func<string, string> NameCheck; // returns null if OK, or a sentence explaining the problem
        public List<string> Options = new List<string>();      // checkbox labels
        public List<bool> OptionValues = new List<bool>();     // their states (in and out)
        public string PrimaryText = "OK";
        public string SecondaryText;       // null: only the primary button
        public string Result = "closed";

        SbInput input;
        Label problem;
        int problemRoom;                   // height reserved under the name box for a message
        readonly List<SbCheckBox> boxes = new List<SbCheckBox>();
        readonly List<Control> belowInput = new List<Control>();  // moved down if a long message needs room
        int footerTop = -1;
        Rectangle iconRect, logoRect;

        public string Run()
        {
            Build();
            // Shown without an owner window. Otherwise Windows may pick another
            // SwitchBambu window (such as the progress window above the tray) as
            // its owner, and close this dialog when that window closes.
            ShowDialog(new NoOwner());
            return Result;
        }

        sealed class NoOwner : IWin32Window { public IntPtr Handle { get { return IntPtr.Zero; } } }

        protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); Native.StyleWindow(Handle); }

        // Escape closes the window without choosing either button.
        protected override bool ProcessDialogKey(Keys keyData)
        {
            if (keyData == Keys.Escape) { Result = "closed"; Close(); return true; }
            return base.ProcessDialogKey(keyData);
        }

        protected override void OnShown(EventArgs e)
        {
            base.OnShown(e);
            // Dialogs come from the tray, so make sure they are not hidden behind other windows.
            Activate();
            if (input != null) { input.Box.Focus(); input.Box.SelectAll(); }
        }

        Label AddLabel(string text, Font font, Color color, int x, int y, int width, ContentAlignment align)
        {
            // The label sizes itself (wrapping at the given width), so the text is never
            // clipped. Centred labels are then moved to the middle of that width.
            Label l = new Label();
            l.Text = text; l.Font = font; l.ForeColor = color; l.BackColor = Theme.Surface;
            l.UseMnemonic = false; l.Padding = Padding.Empty; l.Margin = Padding.Empty;
            l.TextAlign = align;
            l.MaximumSize = new Size(width, 0);
            l.AutoSize = true;
            Controls.Add(l);
            int left = align == ContentAlignment.TopCenter ? x + (width - l.Width) / 2 : x;
            l.Location = new Point(left, y);
            return l;
        }

        void Build()
        {
            SuspendLayout();
            AutoScaleMode = AutoScaleMode.None;
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false; MinimizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            TopMost = true;
            ShowInTaskbar = true;
            BackColor = Theme.Surface;
            ForeColor = Theme.Text;
            Font = Theme.Body(14);
            if (Theme.WindowIcon != null) Icon = Theme.WindowIcon; else ShowIcon = false;

            int W = Theme.S(Hero ? 440 : 460);
            int pad = Theme.S(Hero ? 32 : 24);
            int y = Theme.S(Hero ? 28 : 24);
            int textX = pad, textW = W - pad * 2;
            ContentAlignment align = Hero ? ContentAlignment.TopCenter : ContentAlignment.TopLeft;

            if (Hero)
            {
                if (Theme.Logo != null)
                {
                    int logo = Theme.S(64);
                    logoRect = new Rectangle((W - logo) / 2, y, logo, logo);
                    y += logo + Theme.S(16);
                }
                y = AddLabel(Heading, Theme.Heading(22), Theme.Text, textX, y, textW, align).Bottom + Theme.S(6);
            }
            else
            {
                int icon = Theme.S(28);
                if (!string.IsNullOrEmpty(IconGlyph))
                {
                    iconRect = new Rectangle(pad, y, icon, icon);
                    textX = pad + icon + Theme.S(14);
                    textW = W - textX - pad;
                }
                y = AddLabel(Heading, Theme.Heading(17), Theme.Text, textX, y + Theme.S(2), textW, align).Bottom + Theme.S(6);
            }
            if (!string.IsNullOrEmpty(Body))
                y = AddLabel(Body, Theme.Body(14), Theme.TextSecondary, textX, y, textW, align).Bottom;
            if (!string.IsNullOrEmpty(Note))
                y = AddLabel(Note, Theme.Body(13), Theme.TextMuted, textX, y + Theme.S(10), textW, align).Bottom;

            if (InputLabel != null)
            {
                y += Theme.S(20);
                y = AddLabel(InputLabel, Theme.Body(12.5f), Theme.TextSecondary, textX, y, textW, ContentAlignment.TopLeft).Bottom + Theme.S(6);
                input = new SbInput();
                input.Font = Theme.Body(14);
                input.Box.Placeholder = InputPlaceholder ?? "";
                input.Value = InputValue ?? "";
                input.SetBounds(textX, y, textW, Theme.S(38));
                Controls.Add(input);
                y += input.Height + Theme.S(6);
                if (NameCheck != null)
                {
                    // One line of room for a message under the box; ShowProblem makes more if needed.
                    problem = AddLabel(" ", Theme.Body(12.5f), Theme.Accent, textX, y, textW, ContentAlignment.TopLeft);
                    problemRoom = problem.Height;
                    y = problem.Bottom;
                    problem.Text = "";
                }
            }

            if (Options.Count > 0)
            {
                y += Theme.S(14);
                for (int i = 0; i < Options.Count; i++)
                {
                    SbCheckBox cb = new SbCheckBox();
                    cb.Text = Options[i];
                    cb.Font = Theme.Body(14);
                    cb.Checked = i < OptionValues.Count && OptionValues[i];
                    cb.SetBounds(textX, y, textW, Theme.S(26));
                    Controls.Add(cb);
                    boxes.Add(cb);
                    belowInput.Add(cb);
                    y += Theme.S(32);
                }
            }

            SbButton primary = MakeButton(PrimaryText, true);
            SbButton secondary = SecondaryText != null ? MakeButton(SecondaryText, false) : null;
            primary.Click += delegate { Confirm(); };
            if (secondary != null) secondary.Click += delegate { Result = "secondary"; Close(); };
            AcceptButton = primary;   // Enter clicks the green button; Escape closes (see ProcessDialogKey)

            if (WideButtons)
            {
                y += Theme.S(22);
                int h = Theme.S(40), gap = Theme.S(12);
                int secW = secondary != null ? Theme.S(110) : 0;
                primary.SetBounds(pad, y, W - pad * 2 - (secondary != null ? secW + gap : 0), h);
                if (secondary != null) secondary.SetBounds(W - pad - secW, y, secW, h);
                y += h + pad;
            }
            else
            {
                y += Theme.S(24);
                footerTop = y;
                int h = Theme.S(36), gap = Theme.S(10);
                int right = W - Theme.S(20);
                int top = y + Theme.S(14);
                primary.SetBounds(right - primary.Width, top, primary.Width, h);
                right -= primary.Width + gap;
                if (secondary != null) secondary.SetBounds(right - secondary.Width, top, secondary.Width, h);
                y = top + h + Theme.S(14);
            }
            Controls.Add(primary);
            belowInput.Add(primary);
            if (secondary != null) { Controls.Add(secondary); belowInput.Add(secondary); }

            ClientSize = new Size(W, y);
            ResumeLayout();
        }

        SbButton MakeButton(string text, bool primary)
        {
            SbButton b = new SbButton();
            b.Primary = primary;
            b.Text = text;
            b.Font = primary ? Theme.Bold(14) : Theme.Strong(14);
            b.Width = Math.Max(Theme.S(92), TextRenderer.MeasureText(text, b.Font).Width + Theme.S(36));
            return b;
        }

        // Shows a message under the name box. If it wraps onto more lines than there is
        // room for, the window grows and everything below moves down, so nothing overlaps.
        void ShowProblem(string text)
        {
            problem.Text = text;
            int extra = problem.Height - problemRoom;
            if (extra <= 0) return;
            problemRoom = problem.Height;
            foreach (Control c in belowInput) c.Top += extra;
            if (footerTop >= 0) footerTop += extra;
            ClientSize = new Size(ClientSize.Width, ClientSize.Height + extra);
            Invalidate();
        }

        void Confirm()
        {
            if (input != null)
            {
                string value = input.Value.Trim();
                if (NameCheck != null)
                {
                    string why = NameCheck(value);
                    if (!string.IsNullOrEmpty(why))
                    {
                        ShowProblem(why);
                        input.Box.Focus();
                        input.Box.SelectAll();
                        return;    // keep the window open so the name can be fixed
                    }
                }
                InputValue = value;
            }
            OptionValues.Clear();
            foreach (SbCheckBox cb in boxes) OptionValues.Add(cb.Checked);
            Result = "primary";
            Close();
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;

            if (!logoRect.IsEmpty && Theme.Logo != null) g.DrawImage(Theme.Logo, logoRect);

            if (!iconRect.IsEmpty)
            {
                float w = Theme.S(2);
                RectangleF ring = new RectangleF(iconRect.X + w / 2, iconRect.Y + w / 2, iconRect.Width - w, iconRect.Height - w);
                using (Pen p = new Pen(Theme.Accent, w)) g.DrawEllipse(p, ring);
                using (Font f = Theme.Heading(16))
                    TextRenderer.DrawText(g, IconGlyph, f, iconRect, Theme.Accent, Theme.Surface,
                        TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding);
            }

            if (footerTop >= 0)
                using (Pen p = new Pen(Theme.Border)) g.DrawLine(p, 0, footerTop, ClientSize.Width, footerTop);
        }
    }

    // -----------------------------------------------------------------------
    // The tray menu.
    // -----------------------------------------------------------------------
    public class SbMenu : ContextMenuStrip
    {
        public SbMenu()
        {
            Renderer = new SbMenuRenderer();
            ShowImageMargin = false;
            ShowCheckMargin = false;
            BackColor = Theme.Surface;
            ForeColor = Theme.Text;
            Font = Theme.Body(14);
            Padding = new Padding(0, Theme.S(4), 0, Theme.S(6));
            // Windows sizes menus to their text. Ours draws more (logo, ticks, profile counts), so keep it wide enough.
            MinimumSize = new Size(Theme.S(304), 0);
        }

        protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); Native.StylePopup(Handle); }
    }

    // A submenu (such as "More options") drawn the same way as the main menu.
    public class SbSubMenu : ToolStripDropDownMenu
    {
        public SbSubMenu()
        {
            Renderer = new SbMenuRenderer();
            ShowImageMargin = false;
            ShowCheckMargin = false;
            BackColor = Theme.Surface;
            ForeColor = Theme.Text;
            Font = Theme.Body(14);
            Padding = new Padding(0, Theme.S(4), 0, Theme.S(4));
            MinimumSize = new Size(Theme.S(304), 0);
        }

        protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); Native.StylePopup(Handle); }
    }

    public class SbMenuRenderer : ToolStripRenderer
    {
        protected override void OnRenderToolStripBackground(ToolStripRenderEventArgs e) { e.Graphics.Clear(Theme.Surface); }

        protected override void OnRenderToolStripBorder(ToolStripRenderEventArgs e)
        {
            using (Pen p = new Pen(Theme.Border))
                e.Graphics.DrawRectangle(p, 0, 0, e.ToolStrip.Width - 1, e.ToolStrip.Height - 1);
        }

        protected override void OnRenderSeparator(ToolStripSeparatorRenderEventArgs e)
        {
            int y = e.Item.Height / 2;
            using (Pen p = new Pen(Theme.Border)) e.Graphics.DrawLine(p, 0, y, e.Item.Width, y);
        }

        // Rounded highlight: green wash for the active profile, grey for the row under the mouse.
        protected override void OnRenderMenuItemBackground(ToolStripItemRenderEventArgs e)
        {
            SbProfileItem profile = e.Item as SbProfileItem;
            bool active = profile != null && profile.IsActive;
            bool hot = e.Item.Selected && e.Item.Enabled;
            if (!active && !hot) return;
            Color fill = active ? Theme.RowActive : Theme.RowHover;
            if (active && hot) fill = Theme.Blend(Theme.Surface, Theme.Accent, 0.18);
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            RectangleF r = new RectangleF(Theme.S(6), 1, e.Item.Width - Theme.S(12), e.Item.Height - 2);
            using (GraphicsPath path = Theme.Rounded(r, Theme.S(6)))
            using (SolidBrush b = new SolidBrush(fill)) g.FillPath(b, path);
        }

        protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e)
        {
            e.TextColor = e.Item.Enabled ? Theme.Text : Theme.TextMuted;
            base.OnRenderItemText(e);
        }
    }

    // Top of the menu: logo, "SwitchBambu" and how many profiles there are.
    public class SbMenuHeader : ToolStripMenuItem
    {
        public int ProfileCount;

        public SbMenuHeader() { Enabled = false; AutoSize = false; Size = new Size(Theme.S(300), Theme.S(58)); }

        public override Size GetPreferredSize(Size constrainingSize) { return new Size(Theme.S(300), Theme.S(58)); }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            int x = Theme.S(14);
            int logo = Theme.S(32);
            if (Theme.Logo != null) g.DrawImage(Theme.Logo, new Rectangle(x, (Height - logo) / 2, logo, logo));
            x += logo + Theme.S(12);

            TextFormatFlags f = TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine;
            using (Font title = Theme.Heading(15))
            using (Font small = Theme.Body(12))
            {
                int top = (Height - title.Height - small.Height) / 2;
                Size sw = TextRenderer.MeasureText(g, "Switch", title, Size.Empty, f);
                TextRenderer.DrawText(g, "Switch", title, new Point(x, top), Theme.Text, Theme.Surface, f);
                TextRenderer.DrawText(g, "Bambu", title, new Point(x + sw.Width, top), Theme.Accent, Theme.Surface, f);
                TextRenderer.DrawText(g, "Bambu account switcher", small, new Point(x, top + title.Height), Theme.TextMuted, Theme.Surface, f);

                string count = ProfileCount == 1 ? "1 profile" : ProfileCount + " profiles";
                Size cs = TextRenderer.MeasureText(g, count, small, Size.Empty, f);
                int right = Width - Theme.S(14);
                int cy = (Height - cs.Height) / 2;
                TextRenderer.DrawText(g, count, small, new Point(right - cs.Width, cy), Theme.TextSecondary, Theme.Surface, f);
                int dot = Theme.S(7);
                g.SmoothingMode = SmoothingMode.AntiAlias;
                using (SolidBrush b = new SolidBrush(Theme.Accent))
                    g.FillEllipse(b, right - cs.Width - Theme.S(6) - dot, (Height - dot) / 2f, dot, dot);
            }
        }
    }

    // One row per profile: a green dot and tick for the active one, an empty ring for the others.
    public class SbProfileItem : ToolStripMenuItem
    {
        public bool IsActive;
        public bool IsDefault;             // the profile used when SwitchBambu starts with Windows
        public Color Swatch = Color.Empty; // the profile's chosen colour, if any
        public string ProfileName = "";
        bool compact;

        // A fixed size: Windows would otherwise size the menu to the text and cut off the tick.
        public SbProfileItem() { AutoSize = false; Size = new Size(Theme.S(300), Theme.S(46)); }

        // Compact rows (the left-click account list) are one line: just the name.
        public bool Compact
        {
            get { return compact; }
            set { compact = value; Size = value ? new Size(Theme.S(220), Theme.S(32)) : new Size(Theme.S(300), Theme.S(46)); }
        }

        public override Size GetPreferredSize(Size constrainingSize) { return Size; }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            if (Owner != null) Owner.Renderer.DrawMenuItemBackground(new ToolStripItemRenderEventArgs(g, this));
            g.SmoothingMode = SmoothingMode.AntiAlias;

            bool hot = Selected && Enabled;
            Color back = IsActive ? (hot ? Theme.Blend(Theme.Surface, Theme.Accent, 0.18) : Theme.RowActive)
                                  : (hot ? Theme.RowHover : Theme.Surface);
            int cx = Theme.S(compact ? 22 : 26), cy = Height / 2;
            if (IsActive)
            {
                int d = Theme.S(compact ? 8 : 10);
                using (SolidBrush b = new SolidBrush(Swatch.IsEmpty ? Theme.Accent : Swatch)) g.FillEllipse(b, cx - d / 2f, cy - d / 2f, d, d);
            }
            else
            {
                int d = Theme.S(compact ? 12 : 14);
                if (Swatch.IsEmpty)
                    using (Pen p = new Pen(Theme.TextMuted, Theme.S(1.5f))) g.DrawEllipse(p, cx - d / 2f, cy - d / 2f, d, d);
                else
                    using (SolidBrush b = new SolidBrush(Swatch)) g.FillEllipse(b, cx - d / 2f, cy - d / 2f, d, d);
            }

            TextFormatFlags f = TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis;
            int x = Theme.S(compact ? 38 : 46);
            int w = Width - x - Theme.S(44);
            if (compact)
            {
                // One line: the name, centred vertically.
                using (Font name = IsActive ? Theme.Strong(14) : Theme.Body(14))
                    TextRenderer.DrawText(g, ProfileName, name, new Rectangle(x, 0, w, Height), Theme.Text, back,
                        f | TextFormatFlags.VerticalCenter);
            }
            else
            {
                using (Font name = Theme.Strong(14))
                using (Font small = Theme.Body(12))
                {
                    int top = (Height - name.Height - small.Height) / 2;
                    TextRenderer.DrawText(g, ProfileName, name, new Rectangle(x, top, w, name.Height), Theme.Text, back, f);
                    string status = IsActive ? "Active" : "Click to switch";
                    if (IsDefault) status = IsActive ? "Active \u00B7 Default" : "Default \u00B7 Click to switch";
                    TextRenderer.DrawText(g, status, small,
                        new Rectangle(x, top + name.Height, w, small.Height), IsActive ? Theme.TextSecondary : Theme.TextMuted, back, f);
                }
            }
            if (IsActive)
            {
                float s = Theme.S(compact ? 14 : 16);
                Theme.DrawCheckMark(g, new RectangleF(Width - Theme.S(compact ? 18 : 22) - s, (Height - s) / 2f, s, s), Theme.Accent, Theme.S(2));
            }
        }
    }

    // An ordinary menu command with a small line icon (from Windows' icon font).
    public class SbActionItem : ToolStripMenuItem
    {
        public string Glyph;
        public string Hint;                // small grey text on the right, e.g. "Active"
        public Color Swatch = Color.Empty; // drawn as a colour circle instead of the icon

        public SbActionItem() { AutoSize = false; Size = new Size(Theme.S(300), Theme.S(34)); }

        // Items with a submenu get a dark submenu too.
        protected override ToolStripDropDown CreateDefaultDropDown()
        {
            SbSubMenu sub = new SbSubMenu();
            sub.OwnerItem = this;
            return sub;
        }

        public override Size GetPreferredSize(Size constrainingSize) { return new Size(Theme.S(300), Theme.S(34)); }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            if (Owner != null) Owner.Renderer.DrawMenuItemBackground(new ToolStripItemRenderEventArgs(g, this));
            Color back = Selected && Enabled ? Theme.RowHover : Theme.Surface;
            TextFormatFlags f = TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine | TextFormatFlags.VerticalCenter;

            if (!Swatch.IsEmpty)
            {
                g.SmoothingMode = SmoothingMode.AntiAlias;
                float d = Theme.S(14);
                using (SolidBrush b = new SolidBrush(Swatch)) g.FillEllipse(b, Theme.S(28) - d / 2f, (Height - d) / 2f, d, d);
            }
            Font iconFont = Swatch.IsEmpty ? Theme.IconFont(15) : null;
            if (iconFont != null && !string.IsNullOrEmpty(Glyph))
            {
                using (iconFont)
                    TextRenderer.DrawText(g, Glyph, iconFont, new Rectangle(Theme.S(18), 0, Theme.S(20), Height),
                        Theme.TextSecondary, back, f | TextFormatFlags.HorizontalCenter);
            }
            int textRight = Width - Theme.S(42);
            if (!string.IsNullOrEmpty(Hint))
            {
                using (Font small = Theme.Body(12))
                {
                    Size hs = TextRenderer.MeasureText(g, Hint, small, Size.Empty, f);
                    TextRenderer.DrawText(g, Hint, small, new Rectangle(textRight - hs.Width, 0, hs.Width, Height),
                        Theme.TextMuted, back, f);
                    textRight -= hs.Width + Theme.S(10);
                }
            }
            using (Font font = Theme.Body(14))
                TextRenderer.DrawText(g, Text, font, new Rectangle(Theme.S(48), 0, textRight - Theme.S(48), Height),
                    Enabled ? Theme.Text : Theme.TextMuted, back, f | TextFormatFlags.EndEllipsis);

            if (Checked)
            {
                g.SmoothingMode = SmoothingMode.AntiAlias;
                float s = Theme.S(16);
                Theme.DrawCheckMark(g, new RectangleF(Width - Theme.S(22) - s, (Height - s) / 2f, s, s), Theme.Accent, Theme.S(2));
            }
            else if (HasDropDownItems)
            {
                // A small ">" showing that this item opens a submenu.
                g.SmoothingMode = SmoothingMode.AntiAlias;
                float cx = Width - Theme.S(26), cy = Height / 2f, r = Theme.S(4);
                using (Pen p = new Pen(Theme.TextMuted, Theme.S(1.5f)))
                {
                    p.StartCap = LineCap.Round; p.EndCap = LineCap.Round; p.LineJoin = LineJoin.Round;
                    g.DrawLines(p, new PointF[] { new PointF(cx - r / 2, cy - r), new PointF(cx + r / 2, cy), new PointF(cx - r / 2, cy + r) });
                }
            }
        }
    }

    // -----------------------------------------------------------------------
    // The small "Switching..." window above the tray. It appears without
    // taking the focus, shows a spinner while SwitchBambu works and a tick
    // (or "!") when it is done, and closes by itself a few seconds later.
    // -----------------------------------------------------------------------
    public class SbProgress : Form
    {
        public string Heading = "";
        public string Body = "";
        public int AutoCloseMs = 7000;     // after ShowDone; 0 keeps it open
        public event EventHandler ButtonClick;

        enum Mode { Busy, Done, Warning }
        Mode mode = Mode.Busy;
        readonly Timer tick = new Timer();
        readonly SbButton button = new SbButton();
        float angle;
        int fadeStep;                      // > 0 while fading in, < 0 while fading out
        int doneMs;                        // time shown since ShowDone
        int finalTop;
        Rectangle iconRect, textRect, closeRect;
        bool closeHover;

        const int WS_EX_TOPMOST = 0x8, WS_EX_TOOLWINDOW = 0x80, WS_EX_NOACTIVATE = 0x08000000;

        public SbProgress()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint |
                     ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            AutoScaleMode = AutoScaleMode.None;
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.Manual;
            ShowInTaskbar = false;
            TopMost = true;
            BackColor = Theme.Surface;
            ForeColor = Theme.Text;
            Text = "SwitchBambu";
            Opacity = 0;

            button.Primary = true;
            button.Font = Theme.Bold(13);
            button.Visible = false;
            button.Click += delegate { if (ButtonClick != null) ButtonClick(this, EventArgs.Empty); };
            Controls.Add(button);

            tick.Interval = 30;
            tick.Tick += OnTick;
        }

        // Shown without taking the focus from whatever you are doing, and kept off the taskbar.
        protected override bool ShowWithoutActivation { get { return true; } }
        protected override CreateParams CreateParams
        {
            get { CreateParams cp = base.CreateParams; cp.ExStyle |= WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE; return cp; }
        }
        protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); Native.StylePopup(Handle); }

        // The spinner and the given text. Shows the window if it is not shown yet.
        public void ShowBusy(string heading, string body)
        {
            mode = Mode.Busy; Heading = heading; Body = body ?? "";
            button.Visible = false;
            Relayout();
            if (!Visible) Appear();
        }

        // A tick (or "!" when warning is true), the given text, and an optional green button.
        public void ShowDone(string heading, string body, string buttonText, bool warning)
        {
            mode = warning ? Mode.Warning : Mode.Done; Heading = heading; Body = body ?? "";
            doneMs = 0;
            button.Visible = !string.IsNullOrEmpty(buttonText);
            if (button.Visible)
            {
                button.Text = buttonText;
                button.Width = Math.Max(Theme.S(92), TextRenderer.MeasureText(buttonText, button.Font).Width + Theme.S(32));
            }
            Relayout();
            if (!Visible) Appear();
        }

        // Lets the window repaint the spinner while PowerShell is busy (call it often).
        public void Pump() { Application.DoEvents(); }

        // Fades out, then closes.
        public void Dismiss() { if (Visible && fadeStep >= 0) fadeStep = -1; else if (!Visible) Close(); }

        // Closes at once, without fading (used before another window opens).
        public void CloseNow() { if (IsDisposed) return; tick.Stop(); Close(); }

        void Appear()
        {
            Rectangle area = Screen.PrimaryScreen.WorkingArea;
            int gap = Theme.S(12);
            finalTop = area.Bottom - Height - gap;
            Location = new Point(area.Right - Width - gap, finalTop + Theme.S(14));
            fadeStep = 1;
            Show();
            tick.Start();
        }

        void Relayout()
        {
            int W = Theme.S(340), pad = Theme.S(16), icon = Theme.S(26);
            iconRect = new Rectangle(pad, pad + Theme.S(2), icon, icon);
            int textX = pad + icon + Theme.S(14);
            int textW = W - textX - pad - Theme.S(18);   // room for the close mark
            Size head, body;
            using (Font hf = Theme.Strong(14.5f)) head = TextRenderer.MeasureText(Heading, hf, new Size(textW, 0), TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix);
            using (Font bf = Theme.Body(13)) body = string.IsNullOrEmpty(Body) ? Size.Empty : TextRenderer.MeasureText(Body, bf, new Size(textW, 0), TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix);
            textRect = new Rectangle(textX, pad, textW, head.Height + (body.Height > 0 ? Theme.S(3) + body.Height : 0));
            int bottom = Math.Max(textRect.Bottom, iconRect.Bottom);
            if (button.Visible)
            {
                button.SetBounds(textX, bottom + Theme.S(12), button.Width, Theme.S(32));
                bottom = button.Bottom;
            }
            closeRect = new Rectangle(W - pad - Theme.S(14), pad, Theme.S(14), Theme.S(14));
            int H = bottom + pad;
            if (Visible && Height != H) { finalTop += Height - H; Top += Height - H; }   // grow upwards, staying above the taskbar
            ClientSize = new Size(W, H);
            Invalidate();
        }

        void OnTick(object sender, EventArgs e)
        {
            if (fadeStep > 0)
            {
                fadeStep++;
                Opacity = Math.Min(1.0, fadeStep / 7.0);
                Top = Math.Max(finalTop, Top - Theme.S(2));
                if (Opacity >= 1.0) { fadeStep = 0; Top = finalTop; }
            }
            else if (fadeStep < 0)
            {
                Opacity = Math.Max(0, Opacity - 0.12);
                if (Opacity <= 0) { tick.Stop(); Close(); return; }
            }

            if (mode == Mode.Busy) { angle = (angle + 10) % 360; Invalidate(iconRect); }
            else if (AutoCloseMs > 0 && fadeStep == 0)
            {
                // Waits while the mouse is over the window, so it does not vanish while you read it.
                if (!Bounds.Contains(Cursor.Position)) doneMs += tick.Interval;
                if (doneMs >= AutoCloseMs) fadeStep = -1;
            }
            bool overClose = closeRect.Contains(PointToClient(Cursor.Position));
            if (overClose != closeHover) { closeHover = overClose; Invalidate(closeRect); }
        }

        protected override void OnMouseClick(MouseEventArgs e)
        {
            base.OnMouseClick(e);
            if (closeRect.Contains(e.Location)) Dismiss();
        }

        protected override void OnFormClosed(FormClosedEventArgs e) { tick.Stop(); tick.Dispose(); base.OnFormClosed(e); }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(Theme.Surface);
            g.SmoothingMode = SmoothingMode.AntiAlias;

            // A thin outline (Windows 11 draws its own rounded border too).
            using (Pen p = new Pen(Theme.Border)) g.DrawRectangle(p, 0, 0, ClientSize.Width - 1, ClientSize.Height - 1);

            float w = Theme.S(2.5f);
            RectangleF ring = new RectangleF(iconRect.X + w / 2, iconRect.Y + w / 2, iconRect.Width - w, iconRect.Height - w);
            if (mode == Mode.Busy)
            {
                using (Pen track = new Pen(Theme.Border, w)) g.DrawEllipse(track, ring);
                using (Pen arc = new Pen(Theme.Accent, w))
                {
                    arc.StartCap = LineCap.Round; arc.EndCap = LineCap.Round;
                    g.DrawArc(arc, ring, angle, 100);
                }
            }
            else if (mode == Mode.Done)
            {
                using (SolidBrush b = new SolidBrush(Theme.Accent)) g.FillEllipse(b, ring);
                Theme.DrawCheckMark(g, ring, Theme.OnAccent, Theme.S(2.5f));
            }
            else
            {
                using (Pen p = new Pen(Theme.Accent, Theme.S(2))) g.DrawEllipse(p, ring);
                using (Font f = Theme.Heading(15))
                    TextRenderer.DrawText(g, "!", f, iconRect, Theme.Accent, Theme.Surface,
                        TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding);
            }

            TextFormatFlags flags = TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding;
            using (Font hf = Theme.Strong(14.5f))
            using (Font bf = Theme.Body(13))
            {
                Size head = TextRenderer.MeasureText(Heading, hf, new Size(textRect.Width, 0), TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix);
                TextRenderer.DrawText(g, Heading, hf, new Rectangle(textRect.X, textRect.Y, textRect.Width, head.Height), Theme.Text, Theme.Surface, flags);
                if (!string.IsNullOrEmpty(Body))
                    TextRenderer.DrawText(g, Body, bf, new Rectangle(textRect.X, textRect.Y + head.Height + Theme.S(3), textRect.Width, textRect.Height), Theme.TextSecondary, Theme.Surface, flags);
            }

            // The close mark: a small "x".
            using (Pen p = new Pen(closeHover ? Theme.Text : Theme.TextMuted, Theme.S(1.5f)))
            {
                p.StartCap = LineCap.Round; p.EndCap = LineCap.Round;
                float i = Theme.S(3);
                g.DrawLine(p, closeRect.Left + i, closeRect.Top + i, closeRect.Right - i, closeRect.Bottom - i);
                g.DrawLine(p, closeRect.Right - i, closeRect.Top + i, closeRect.Left + i, closeRect.Bottom - i);
            }
        }
    }
}
