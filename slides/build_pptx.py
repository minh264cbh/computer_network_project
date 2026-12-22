"""Generate a clean 16:9 PowerPoint presentation (.pptx) from real VPN Lab results."""

from __future__ import annotations

from pathlib import Path

from pptx import Presentation
from pptx.dml.color import RGBColor
from pptx.enum.shapes import MSO_SHAPE
from pptx.enum.text import PP_ALIGN
from pptx.util import Inches, Pt

ROOT = Path(__file__).resolve().parent.parent
CHARTS = ROOT / "vpnlab" / "results" / "charts"
HINH = Path(__file__).resolve().parent / "hinh"
OUT_PPTX = Path(__file__).resolve().parent / "VPN_WireGuard_vs_IPsec_Final.pptx"

NAVY = RGBColor(12, 74, 110)        # Deep Ocean Blue (cool text & table headers, zero black)
WG_BLUE = RGBColor(2, 132, 199)     # Cool Sky Blue (WireGuard accent)
IP_ORANGE = RGBColor(13, 148, 136)  # Cool Teal (IPsec accent — zero warm/purple)
SLATE = RGBColor(3, 105, 161)       # Steel Blue (body text)
LIGHT_BG = RGBColor(240, 249, 255)  # Ice Blue card/row background
BORDER = RGBColor(186, 230, 253)    # Soft Sky border
WHITE = RGBColor(255, 255, 255)
GREEN = RGBColor(13, 148, 136)      # Cool Teal
RED = RGBColor(2, 132, 199)         # Cool Blue highlight
COVER_BG = RGBColor(239, 246, 255)  # Crisp Ice Blue cover background
SUB_PINK = RGBColor(14, 116, 144)   # Cool Cyan-Teal subtitle


def add_header(slide, title: str, subtitle: str = "", page_num: int | None = None) -> None:
    bar = slide.shapes.add_shape(MSO_SHAPE.RECTANGLE, Inches(0), Inches(0), Inches(13.333), Inches(0.08))
    bar.fill.solid()
    bar.fill.fore_color.rgb = WG_BLUE
    bar.line.fill.background()

    tb = slide.shapes.add_textbox(Inches(0.6), Inches(0.25), Inches(11.8), Inches(0.85))
    tf = tb.text_frame
    tf.word_wrap = True
    p = tf.paragraphs[0]
    p.text = title
    p.font.size = Pt(26)
    p.font.bold = True
    p.font.color.rgb = NAVY

    if subtitle:
        p2 = tf.add_paragraph()
        p2.text = subtitle
        p2.font.size = Pt(13)
        p2.font.color.rgb = SLATE

    if page_num is not None:
        ft = slide.shapes.add_textbox(Inches(12.2), Inches(7.1), Inches(0.8), Inches(0.3))
        fp = ft.text_frame.paragraphs[0]
        fp.text = str(page_num)
        fp.alignment = PP_ALIGN.RIGHT
        fp.font.size = Pt(11)
        fp.font.color.rgb = SLATE


def add_bullets(slide, left: float, top: float, width: float, height: float, items: list[tuple[str, str]], font_size: int = 15) -> None:
    tb = slide.shapes.add_textbox(Inches(left), Inches(top), Inches(width), Inches(height))
    tf = tb.text_frame
    tf.word_wrap = True
    for idx, (lead, body) in enumerate(items):
        p = tf.paragraphs[0] if idx == 0 else tf.add_paragraph()
        p.space_after = Pt(8)
        r1 = p.add_run()
        r1.text = f"• {lead}: " if lead else "• "
        r1.font.bold = bool(lead)
        r1.font.size = Pt(font_size)
        r1.font.color.rgb = NAVY
        r2 = p.add_run()
        r2.text = body
        r2.font.size = Pt(font_size)
        r2.font.color.rgb = SLATE


def add_table(slide, left: float, top: float, width: float, height: float, headers: list[str], rows: list[list[str]], font_size: int = 12) -> None:
    table_shape = slide.shapes.add_table(len(rows) + 1, len(headers), Inches(left), Inches(top), Inches(width), Inches(height))
    table = table_shape.table
    for c, h in enumerate(headers):
        cell = table.cell(0, c)
        cell.fill.solid()
        cell.fill.fore_color.rgb = NAVY
        p = cell.text_frame.paragraphs[0]
        p.text = h
        p.font.bold = True
        p.font.size = Pt(font_size)
        p.font.color.rgb = WHITE

    for r_idx, row in enumerate(rows, start=1):
        bg = WHITE if r_idx % 2 == 1 else LIGHT_BG
        for c_idx, val in enumerate(row):
            cell = table.cell(r_idx, c_idx)
            cell.fill.solid()
            cell.fill.fore_color.rgb = bg
            p = cell.text_frame.paragraphs[0]
            p.text = val
            p.font.size = Pt(font_size)
            p.font.color.rgb = NAVY


def add_card(slide, left: float, top: float, width: float, height: float, title: str, accent: RGBColor, items: list[tuple[str, str]]) -> None:
    box = slide.shapes.add_shape(MSO_SHAPE.ROUNDED_RECTANGLE, Inches(left), Inches(top), Inches(width), Inches(height))
    box.fill.solid()
    box.fill.fore_color.rgb = LIGHT_BG
    box.line.color.rgb = BORDER

    hdr = slide.shapes.add_textbox(Inches(left + 0.2), Inches(top + 0.12), Inches(width - 0.4), Inches(0.45))
    hp = hdr.text_frame.paragraphs[0]
    hp.text = title
    hp.font.bold = True
    hp.font.size = Pt(17)
    hp.font.color.rgb = accent

    add_bullets(slide, left + 0.2, top + 0.58, width - 0.4, height - 0.7, items, font_size=14)


def add_notes(slide, text: str) -> None:
    slide.notes_slide.notes_text_frame.text = text


def build_deck() -> Path:
    prs = Presentation()
    prs.slide_width = Inches(13.333)
    prs.slide_height = Inches(7.5)
    blank = prs.slide_layouts[6]

    # 1. Title (Light Rose Cover — clean, bright, zero dark/black)
    s = prs.slides.add_slide(blank)
    bg = s.shapes.add_shape(MSO_SHAPE.RECTANGLE, Inches(0), Inches(0), Inches(13.333), Inches(7.5))
    bg.fill.solid()
    bg.fill.fore_color.rgb = COVER_BG
    bg.line.fill.background()
    accent_bar = s.shapes.add_shape(MSO_SHAPE.RECTANGLE, Inches(0), Inches(0), Inches(0.28), Inches(7.5))
    accent_bar.fill.solid()
    accent_bar.fill.fore_color.rgb = WG_BLUE
    accent_bar.line.fill.background()

    tb = s.shapes.add_textbox(Inches(1.1), Inches(2.0), Inches(11.3), Inches(3.2))
    tf = tb.text_frame
    tf.word_wrap = True
    p = tf.paragraphs[0]
    p.text = "Virtual Private Networks:\nWireGuard và IPsec"
    p.font.size = Pt(44)
    p.font.bold = True
    p.font.color.rgb = NAVY

    p2 = tf.add_paragraph()
    p2.space_before = Pt(18)
    p2.text = "Môn: Mạng máy tính (Computer Networks) — Phân tích Kiến trúc L3/L4, Mật mã & Thực nghiệm Linux Namespaces"
    p2.font.size = Pt(18)
    p2.font.color.rgb = WG_BLUE

    p3 = tf.add_paragraph()
    p3.space_before = Pt(36)
    p3.text = "Sinh viên thực hiện: <Họ tên – MSSV>   |   Ubuntu 26.04 LTS · Kernel 7.0 · strongSwan 6.0.4 · WireGuard"
    p3.font.size = Pt(14)
    p3.font.color.rgb = SUB_PINK
    add_notes(s, "Giới thiệu đề tài: so sánh WireGuard và IPsec dưới cả góc độ Mạng máy tính (L3/L4) lẫn Mật mã, kèm bộ lab tự động trên Linux Namespaces.")

    # 2. Agenda
    s = prs.slides.add_slide(blank)
    add_header(s, "Nội dung trình bày", "Kết hợp Lý thuyết Mạng + Mật mã & 7 Thí nghiệm thực chứng", 2)
    add_card(s, 0.6, 1.35, 5.9, 5.4, "Phần 1 — Lý thuyết & Kiến trúc", WG_BLUE, [
        ("1. Bài toán VPN", "Underlay vs. Overlay, 4 mục tiêu an ninh, ARP (NOARP)"),
        ("2. Nền tảng Mật mã", "AEAD, ECDH/PFS, Anti-replay, CRC vs. AEAD, TCP-over-TCP"),
        ("3. IPsec (RFC 4301)", "AH vs. ESP, Tunnel mode, SA/SPD/SAD (XFRM), IKEv2 2-RTT"),
        ("4. WireGuard", "Kernel 4K dòng, Cryptokey Routing, Noise IK 1-RTT"),
    ])
    add_card(s, 6.8, 1.35, 5.9, 5.4, "Phần 2 — Thực nghiệm Linux Namespaces", IP_ORANGE, [
        ("EXP-1 & EXP-2", "Overhead từng byte (0B sai số), Leak Check, Routing/Config"),
        ("EXP-3 (NAT/PAT)", "WG qua NAT, IPsec NAT-T UDP 4500 (+8B), AH thất bại"),
        ("EXP-4 (MTU/MSS)", "ICMP Frag Needed (1420), MTU Black Hole & MSS Clamping"),
        ("EXP-5, 6, 7", "Raw CPU vs. WAN 100Mbps (1-RTT/2-RTT), Roaming, Stealth & DNS Leak"),
    ])

    # 3. VPN & Tunneling + ARP
    s = prs.slides.add_slide(blank)
    add_header(s, "1. Bài toán Site-to-Site VPN: Underlay vs. Overlay", "Kurose & Ross §8.7 · Kết nối 2 LAN private qua Internet không tin cậy", 3)
    add_bullets(s, 0.6, 1.3, 12.1, 2.2, [
        ("Vấn đề", "Hai LAN (10.1.0.0/24 & 10.2.0.0/24) dùng IP private — Internet (Underlay) không định tuyến và dễ bị nghe lén/giả mạo."),
        ("Tunneling + Mật mã", "Gateway bọc toàn bộ gói IP gốc (Overlay) thành payload được mã hoá & xác thực trong gói IP public mới."),
        ("ARP & Layer 3 VPN", "Host chỉ dùng ARP tìm MAC của gateway LAN; giao diện tunnel (wg0) mang cờ POINTOPOINT,NOARP — không truyền Ethernet/ARP qua WAN."),
    ])
    add_table(s, 0.6, 3.85, 12.1, 2.6,
        ["Thành phần gói tin trên dây", "Vai trò", "Ai đọc được trên Internet?"],
        [
            ["Outer IP Header (20B: 203.0.113.1 → 198.51.100.1)", "Định tuyến qua router Internet (Underlay)", "Mọi router & kẻ nghe lén"],
            ["VPN Header (UDP 51820 / ESP SPI+Seq / NAT-T 4500)", "Định danh phiên/tunnel & chống replay", "Mọi router & kẻ nghe lén"],
            ["Encrypted(Inner IP 10.1→10.2 + TCP/ICMP + Data)", "Gói tin nội bộ (Overlay) được bảo mật", "CHỈ 2 Gateway (gwA, gwB)"],
            ["AEAD Auth Tag (Poly1305 / ICV 16B)", "Đảm bảo toàn vẹn & xác thực nguồn gốc", "Kiểm chứng bởi Gateway nhận"],
        ], font_size=13)

    # 4. Crypto Foundations + CRC vs AEAD + TCP-over-TCP
    s = prs.slides.add_slide(blank)
    add_header(s, "2. Nền tảng Mật mã & Tương tác Giao thức Mạng", "Bảo toàn 100% chiều sâu Crypto + liên hệ trực tiếp Datalink & Transport Layer", 4)
    add_table(s, 0.6, 1.3, 12.1, 3.4,
        ["Cơ chế", "IPsec (strongSwan lab)", "WireGuard (cố định)", "Ý nghĩa bảo mật / mạng"],
        [
            ["Mã hoá + Toàn vẹn (AEAD)", "AES-128-GCM (hoặc ChaCha20)", "ChaCha20-Poly1305", "Bí mật + phát hiện sửa gói (khác CRC L2)"],
            ["Trao đổi khoá & PFS", "ECP256 (IKE_SA_INIT + rekey)", "Curve25519 (rekey mỗi 120s)", "Lộ khoá dài hạn không lộ phiên cũ"],
            ["Hash / KDF & Xác thực", "SHA-256 / PSK, X.509, EAP", "BLAKE2s + HKDF / Public Key", "Xác thực peer & sinh khoá phiên độc lập"],
            ["Anti-Replay & DoS", "Seq 32/64-bit + Cookie IKEv2", "Counter 64-bit + TAI64N + Cookie", "Chặn phát lại & chống cạn kiệt CPU"],
        ], font_size=12)
    add_bullets(s, 0.6, 5.05, 12.1, 1.8, [
        ("CRC/Checksum (Ch. 3) vs. AEAD Tag", "CRC chỉ phát hiện lỗi bit ngẫu nhiên trên đường truyền; AEAD dùng khoá bí mật ngăn kẻ tấn công sửa gói có chủ đích."),
        ("Tại sao L3 VPN chạy trên UDP/ESP chứ không dùng TCP?", "Tránh TCP-over-TCP Meltdown: 2 vòng điều khiển tắc nghẽn & truyền lại chồng chéo làm tụt băng thông khi mất gói."),
    ], font_size=14)

    # 5. IPsec Architecture
    s = prs.slides.add_slide(blank)
    add_header(s, "3. Kiến trúc IPsec: AH, ESP, XFRM & IKEv2 (2-RTT)", "RFC 4301 / 4302 / 4303 / 7296 — Chuẩn doanh nghiệp lâu đời", 5)
    add_card(s, 0.6, 1.35, 5.9, 5.5, "Giao thức & Data Plane (Linux XFRM)", IP_ORANGE, [
        ("AH (IP proto 51)", "Chỉ xác thực, phủ cả Outer IP → hỏng khi qua NAT."),
        ("ESP (IP proto 50)", "Mã hoá + xác thực; ICV không phủ Outer IP → hỗ trợ NAT-T."),
        ("Tunnel Mode", "Bọc toàn bộ gói IP gốc, che địa chỉ private 10.x (Site-to-Site)."),
        ("SA, SPD & SAD", "SA là hợp đồng 1 chiều (SPI + Key). Kernel lọc bằng SPD (ip xfrm policy) và tra khoá tại SAD (ip xfrm state)."),
    ])
    add_card(s, 6.8, 1.35, 5.9, 5.5, "Control Plane: IKEv2 (4 bản tin = 2-RTT)", NAVY, [
        ("Msg 1–2 (IKE_SA_INIT)", "Đàm phán proposals, trao đổi DH, nonce, phát hiện NAT (NAT_DETECTION_SOURCE_IP)."),
        ("Msg 3–4 (IKE_AUTH)", "Xác thực PSK/Cert trong kênh đã mã hoá, trao đổi Traffic Selectors & lập cặp CHILD_SA."),
        ("Quá trình Rekey", "CREATE_CHILD_SA đổi SPI & khoá định kỳ để duy trì PFS."),
        ("Ưu & Nhược", "Chuẩn IETF, hỗ trợ PKI/EAP & mọi router; nhưng codebase lớn (~hundreds kLOC), cấu hình phức tạp."),
    ])

    # 5b. ESP Format + Transport vs Tunnel Mode (from teammate framework)
    s = prs.slides.add_slide(blank)
    add_header(s, "3b. IPsec: Định dạng gói ESP & Transport vs. Tunnel Mode", "Cấu trúc byte ESP (RFC 4303) và lý do đề tài Site-to-Site chọn Tunnel Mode", 6)
    esp_hdr = s.shapes.add_textbox(Inches(0.6), Inches(1.25), Inches(12.1), Inches(0.35))
    esp_hdr.text_frame.paragraphs[0].text = "Định dạng gói ESP (AES-128-GCM):"
    esp_hdr.text_frame.paragraphs[0].font.bold = True
    esp_hdr.text_frame.paragraphs[0].font.size = Pt(15)
    esp_hdr.text_frame.paragraphs[0].font.color.rgb = NAVY

    esp_blocks = [
        (0.6, 1.6, "SPI (4B)", WHITE, NAVY),
        (2.2, 1.6, "Seq (4B)", WHITE, NAVY),
        (3.8, 1.4, "IV (8B)", WHITE, SLATE),
        (5.2, 4.1, "Payload: Inner IP + Data (MÃ HOÁ)", NAVY, RGBColor(224, 242, 254)),
        (9.3, 2.1, "Pad + Len + Next", NAVY, RGBColor(224, 242, 254)),
        (11.4, 1.3, "ICV (16B)", WHITE, IP_ORANGE),
    ]
    for bx, bw, btxt, fg, bfill in esp_blocks:
        shp = s.shapes.add_shape(MSO_SHAPE.RECTANGLE, Inches(bx), Inches(1.65), Inches(bw), Inches(0.65))
        shp.fill.solid()
        shp.fill.fore_color.rgb = bfill
        shp.line.color.rgb = NAVY
        p = shp.text_frame.paragraphs[0]
        p.text = btxt
        p.alignment = PP_ALIGN.CENTER
        p.font.bold = True
        p.font.size = Pt(12)
        p.font.color.rgb = fg

    add_table(s, 0.6, 2.65, 12.1, 2.7,
        ["Chế độ", "Cấu trúc gói tin trên dây", "Che IP gốc?", "Ứng dụng"],
        [
            ["Gói gốc", "[ IP gốc | TCP | Dữ liệu ]", "—", "Giao tiếp thông thường"],
            ["Transport Mode", "[ IP gốc | ESP | Mã hoá(TCP | Dữ liệu) | ICV ]", "Không", "Host-to-Host (hoặc bọc thêm GRE)"],
            ["Tunnel Mode (Lab dùng)", "[ IP mới | ESP | Mã hoá(IP gốc | TCP | Dữ liệu) | ICV ]", "Có (ẩn 10.x)", "Site-to-Site giữa 2 Gateway"],
        ], font_size=13)
    add_bullets(s, 0.6, 5.6, 12.1, 1.2, [
        ("Tại sao dùng Tunnel Mode?", "Gateway gwA/gwB mã hoá thay cho hostA/hostB và giấu toàn bộ địa chỉ private 10.1.0.2 → 10.2.0.2 khỏi Internet."),
    ], font_size=14)

    # 6. WireGuard Architecture
    s = prs.slides.add_slide(blank)
    add_header(s, "4. Kiến trúc WireGuard: Tối giản, Route-Based & 1-RTT", "Jason A. Donenfeld (NDSS 2017) — Tích hợp nhân Linux từ 5.6", 6)
    add_card(s, 0.6, 1.35, 5.9, 5.5, "Triết lý & Cryptokey Routing", WG_BLUE, [
        ("Codebase siêu gọn", "~4.000 dòng C trong kernel; không có cipher agility → triệt tiêu downgrade attack."),
        ("Route-based (wg0)", "Tạo card mạng ảo chuẩn; gói tin vào tunnel qua bảng ip route bình thường."),
        ("Cryptokey Routing", "AllowedIPs vừa là bảng định tuyến chọn Peer (chiều đi), vừa là ACL chống giả mạo IP nguồn (chiều về)."),
        ("Overhead IPv4", "20 IP + 8 UDP + 16 WG Hdr + 16 Tag = 60B (+ pad bội 16B)."),
      ])
    add_card(s, 6.8, 1.35, 5.9, 5.5, "Handshake 1-RTT, Stealth & Roaming", NAVY, [
        ("Noise_IK (2 bản tin)", "Type 1 Initiation (148B) → Type 2 Response (92B) → gửi Data ngay sau đúng 1-RTT."),
        ("Rekey tự động", "Đổi khoá phiên mỗi 120 giây (REKEY_AFTER_TIME) → PFS liên tục."),
        ("Stealth (Im lặng)", "Không trả lời bất kỳ gói nào không xác thực được mac1 → miễn nhiễm port scan."),
        ("Roaming tự nhiên", "Peer tự cập nhật Endpoint theo gói hợp lệ gần nhất (đổi Wi-Fi ↔ 4G không rớt tunnel)."),
    ])

    # 7. Topology
    s = prs.slides.add_slide(blank)
    add_header(s, "5. Mô hình Thực nghiệm trên Linux Network Namespaces", "Tái lập 100% trên 1 VM Ubuntu 26.04 (Kernel 7.0, 4 vCPU AMD Ryzen 7 7840H, AES-NI)", 7)
    add_table(s, 0.6, 1.35, 12.1, 3.3,
        ["Namespace", "Interface & IP (Core)", "IP khi bật --nat (EXP-3)", "Vai trò"],
        [
            ["hostA", "hA-eth0: 10.1.0.2/24", "10.1.0.2/24", "Client LAN A (ping, iperf3 -c, DNS query)"],
            ["gwA", "gA-lan: 10.1.0.1 | gA-wan: 203.0.113.1", "gA-wan: 192.168.100.2/24", "VPN Gateway Site A (wg0 / charon)"],
            ["natA (EXP-3)", "(không dùng ở Core)", "nA-in: .100.1 | nA-out: 203.0.113.1", "Dynamic NAT/PAT (MASQUERADE + conntrack)"],
            ["inet", "i-a: 203.0.113.254 | i-b: 198.51.100.254", "Giữ nguyên (chỉ biết IP public)", "Internet giả lập + tc netem/tbf WAN shaper"],
            ["gwB & hostB", "gwB: 198.51.100.1 / 10.2.0.1 | hostB: 10.2.0.2", "Giữ nguyên", "VPN Gateway Site B & Server (iperf3 -s)"],
        ], font_size=12)
    add_bullets(s, 0.6, 4.95, 12.1, 1.8, [
        ("Cô lập chuẩn xác", "inet không biết dải private 10.x → khi chưa bật VPN, hostA ping hostB thất bại 100%."),
        ("Đối chứng công bằng", "Chạy cùng phần cứng: Baseline (plaintext), WireGuard, IPsec AES-128-GCM và IPsec ChaCha20-Poly1305."),
    ], font_size=14)

    # 8. EXP-1 Wireshark Evidence (3 real Wireshark GUI screenshots)
    s = prs.slides.add_slide(blank)
    add_header(s, "6. EXP-1: Bằng chứng Wireshark trên đường Internet (inet)", "Ảnh chụp trực tiếp từ Wireshark mở captures/{baseline,wg,ipsec}_outer.pcap", 8)
    cols_ws = [
        (0.45, "Baseline (Plaintext ICMP)", SLATE, "ws_real_baseline.png"),
        (4.60, "WireGuard (UDP 51820)", WG_BLUE, "ws_real_wg.png"),
        (8.75, "IPsec ESP (Proto 50)", IP_ORANGE, "ws_real_ipsec.png"),
    ]
    for x, cap, col, img in cols_ws:
        lbl = s.shapes.add_textbox(Inches(x), Inches(1.25), Inches(4.05), Inches(0.35))
        lp = lbl.text_frame.paragraphs[0]
        lp.text = cap
        lp.alignment = PP_ALIGN.CENTER
        lp.font.bold = True
        lp.font.size = Pt(14)
        lp.font.color.rgb = col
        s.shapes.add_picture(str(HINH / img), Inches(x), Inches(1.65), width=Inches(4.05))
    add_bullets(s, 0.45, 4.35, 12.4, 2.4, [
        ("Baseline (trái)", "Lộ hoàn toàn IP nội bộ 10.1.0.2 → 10.2.0.2 và nội dung ICMP Echo (1038 B frame = 1024 B IP + 14 B Eth)."),
        ("WireGuard & IPsec (giữa & phải)", "Chỉ thấy IP public của 2 gateway (203.0.113.1 ↔ 198.51.100.1) và dữ liệu mã hoá (0 gói ICMP rò rỉ)."),
    ], font_size=14)
    add_notes(s, "Ảnh chụp thật từ Wireshark GUI: Baseline lộ IP 10.x, WireGuard và IPsec che hoàn toàn IP nội bộ.")

    # 8b. EXP-1 Overhead
    s = prs.slides.add_slide(blank)
    add_header(s, "6b. EXP-1: Encapsulation Overhead & Kiểm tra Rò rỉ", "Số liệu thực đo bằng tshark khớp 0-byte sai số với công thức lý thuyết", 9)
    s.shapes.add_picture(str(CHARTS / "01_overhead_breakdown.png"), Inches(0.5), Inches(1.35), width=Inches(7.3))
    add_table(s, 8.0, 1.45, 4.8, 2.5,
        ["Inner", "WG Outer", "IPsec Outer", "NAT-T"],
        [
            ["84 B", "156 B (+72)", "140 B (+56)", "—"],
            ["528 B", "588 B (+60)", "584 B (+56)", "—"],
            ["1024 B", "1084 B (+60)", "1080 B (+56)", "1088 B (+64)"],
        ], font_size=12)
    add_bullets(s, 8.0, 4.2, 4.8, 2.6, [
        ("Gói nhỏ (84B)", "WG tốn +72B do đệm lên bội 16 (+12B) + 8B UDP; ESP chỉ căn lề 4B (+56B)."),
        ("Gói lớn (1024B)", "Chênh lệch còn 4B (hiệu suất 94.5% vs 94.8%)."),
        ("Leak Check (inet)", "Baseline lộ 18 gói ICMP; WG & IPsec = 0 gói rò rỉ."),
    ], font_size=13)

    # 9. EXP-2 Routing & Config
    s = prs.slides.add_slide(blank)
    add_header(s, "7. EXP-2: Kiến trúc Định tuyến & Độ phức tạp Cấu hình", "So sánh Route-based (Forwarding Table) vs. Policy-based (Kernel XFRM)", 9)
    add_table(s, 0.6, 1.4, 12.1, 3.6,
        ["Tiêu chí", "WireGuard (wg0.conf)", "IPsec (strongSwan swanctl.conf)"],
        [
            ["Mô hình L3", "Route-based: 10.2.0.0/24 dev wg0 (ip route)", "Policy-based: SPD (ip xfrm policy) + table 220"],
            ["Interface ảo", "wg0 (POINTOPOINT,NOARP, MTU 1420)", "Không tạo interface tunnel riêng"],
            ["Số dòng config (gwA)", "8 dòng thực (9 dòng tổng)", "33 dòng thực (34 dòng tổng) — gấp >4×"],
            ["Daemon nền", "0 daemon (100% xử lý trong kernel)", "1 daemon (charon) + socket VICI"],
            ["Công cụ chẩn đoán", "wg show, ip route get 10.2.0.2", "swanctl --list-sas, ip xfrm policy/state"],
        ], font_size=13)
    add_bullets(s, 0.6, 5.25, 12.1, 1.5, [
        ("Điểm ăn tiền ở tầng Mạng", "WireGuard gắn liền với bảng chuyển tiếp IP chuẩn (Ch. 4); IPsec can thiệp bằng bộ lọc chính sách XFRM tại kernel hook."),
    ], font_size=14)

    # 9b. Side-by-side Config Code (from teammate framework, updated with real 8 vs 33 lines)
    s = prs.slides.add_slide(blank)
    add_header(s, "7b. So sánh trực tiếp File Cấu hình trên gwA", "WireGuard (8 dòng) vs. strongSwan IPsec (33 dòng)", 11)
    wg_code = (
        "[Interface]\n"
        "PrivateKey = <private_key_gwA>\n"
        "Address    = 10.255.0.1/30\n"
        "ListenPort = 51820\n\n"
        "[Peer]\n"
        "PublicKey  = <public_key_gwB>\n"
        "Endpoint   = 198.51.100.1:51820\n"
        "AllowedIPs = 10.2.0.0/24, 10.255.0.2/32"
    )
    ipsec_code = (
        "connections {\n"
        "  site-to-site {\n"
        "    version = 2; mobike = yes\n"
        "    local_addrs = 203.0.113.1; remote_addrs = 198.51.100.1\n"
        "    proposals = aes128gcm16-prfsha256-ecp256\n"
        "    local { auth = psk; id = gwA.lab }\n"
        "    remote { auth = psk; id = gwB.lab }\n"
        "    children {\n"
        "      lan-to-lan {\n"
        "        mode = tunnel; start_action = trap\n"
        "        local_ts = 10.1.0.0/24; remote_ts = 10.2.0.0/24\n"
        "        esp_proposals = aes128gcm16-ecp256\n"
        "      }\n"
        "    }\n"
        "  }\n"
        "}\n"
        "secrets { ike-lab { id-a=gwA.lab; id-b=gwB.lab; secret=\"...\" } }"
    )
    for cx, title, col, code in [
        (0.55, "WireGuard: wg0.conf (8 dòng thực)", WG_BLUE, wg_code),
        (6.45, "IPsec: swanctl.conf (33 dòng thực)", IP_ORANGE, ipsec_code),
    ]:
        card = s.shapes.add_shape(MSO_SHAPE.ROUNDED_RECTANGLE, Inches(cx), Inches(1.35), Inches(5.65 if cx < 1 else 6.3), Inches(5.4))
        card.fill.solid()
        card.fill.fore_color.rgb = LIGHT_BG
        card.line.color.rgb = BORDER
        ht = s.shapes.add_textbox(Inches(cx + 0.2), Inches(1.48), Inches(5.3), Inches(0.4))
        hp = ht.text_frame.paragraphs[0]
        hp.text = title
        hp.font.bold = True
        hp.font.size = Pt(15)
        hp.font.color.rgb = col
        ct = s.shapes.add_textbox(Inches(cx + 0.2), Inches(1.95), Inches(5.25 if cx < 1 else 5.95), Inches(4.6))
        ct.text_frame.word_wrap = True
        cp = ct.text_frame.paragraphs[0]
        cp.text = code
        cp.font.name = "Consolas"
        cp.font.size = Pt(11)
        cp.font.color.rgb = NAVY

    # 10. EXP-3 NAT/PAT
    s = prs.slides.add_slide(blank)
    add_header(s, "8. EXP-3: Dynamic NAT / PAT Traversal (Ch. 4)", "Thực nghiệm trên Topology 6-ns với router natA (MASQUERADE + conntrack)", 10)
    add_table(s, 0.6, 1.4, 12.1, 2.8,
        ["Kịch bản qua natA", "Giao thức & Port", "Kết quả", "Overhead (1024B)", "Bằng chứng thực nghiệm"],
        [
            ["3A. WireGuard", "UDP 51820", "Hoạt động", "+60 B (+0B thêm)", "conntrack [ASSURED]; gwB tự học 203.0.113.1:51820 (3.27 KiB)"],
            ["3B. IPsec ESP", "espinudp (UDP 4500)", "Hoạt động", "+64 B (+8B UDP)", "Tự phát hiện NAT → chuyển UDP 4500, ping PASS 1088B"],
            ["3C. IPsec AH", "AH (IP proto 51)", "Thất bại", "—", "NAT đổi Outer IP nguồn → sai ICV, 100% packet loss"],
        ], font_size=12)
    add_bullets(s, 0.6, 4.55, 12.1, 2.2, [
        ("Tại sao NAT cần Port?", "Dynamic PAT ánh xạ cặp Inside IP:Port ↔ Outside IP:Port. ESP thuần (proto 50) không có port → buộc phải bọc ESP-in-UDP (NAT-T)."),
        ("Bài học thực tế", "Không bao giờ dùng AH khi có NAT trên đường đi; WireGuard vượt NAT tự nhiên không tốn thêm header."),
    ], font_size=14)

    # 11. EXP-4 MTU & MSS
    s = prs.slides.add_slide(blank)
    add_header(s, "9. EXP-4: Path MTU Discovery, Black Hole & TCP MSS Clamping", "Kết nối trực tiếp Ch. 3 (MTU 1500B), Ch. 4 (ICMP) và Lec. 8 (TCP SYN MSS)", 11)
    add_table(s, 0.6, 1.35, 5.8, 2.7,
        ["Inner IP (ping -M do)", "Baseline", "WireGuard", "IPsec"],
        [
            ["1500 B (s=1472)", "PASS", "FAIL (MTU 1420)", "FAIL (MTU 1446)"],
            ["1448 B (s=1420)", "PASS", "FAIL (MTU 1420)", "FAIL (MTU 1446)"],
            ["1420 B (s=1392)", "PASS", "PASS", "PASS"],
        ], font_size=12)
    add_card(s, 6.7, 1.35, 6.0, 5.3, "Demo MTU Black Hole & Khắc phục", IP_ORANGE, [
        ("Bước 1 — Chặn ICMP Frag-Needed", "Mô phỏng firewall chặn nhầm ICMP Type 3 Code 4 trên gwA."),
        ("Triệu chứng kinh điển", "ping nhỏ (56B) PASS; TCP SYN mang MSS = 1460 → iperf3 tụt về 0.00 Mbps (treo hoàn toàn!)."),
        ("Bước 2 — Bật TCP MSS Clamping", "iptables -t mangle ... TCPMSS --clamp-mss-to-pmtu."),
        ("Kết quả phục hồi", "tshark xác nhận MSS hạ 1460 → 1380 (1420−40); iperf3 vọt lên 655.28 Mbps!"),
    ])
    add_bullets(s, 0.6, 4.35, 5.8, 2.2, [
        ("PMTUD hoạt động", "Bắt được gói ICMP Type 3 Code 4 (Next-Hop MTU = 1420) trả về cho hostA."),
        ("Ý nghĩa", "Giải thích vì sao wg0 đặt MTU 1420 (trừ sẵn 80B cho cả IPv6)."),
    ], font_size=13)

    # 12. EXP-5A Raw CPU
    s = prs.slides.add_slide(blank)
    add_header(s, "10. EXP-5A: Raw CPU Throughput & So sánh Cùng Thuật Toán", "Chạy trên 1 VM (4 vCPU, AES-NI: YES) — Đo năng lực xử lý crypto của kernel", 12)
    s.shapes.add_picture(str(CHARTS / "02_throughput_raw.png"), Inches(0.5), Inches(1.35), width=Inches(7.3))
    add_table(s, 8.0, 1.45, 4.8, 2.5,
        ["Chế độ", "P=1 (Mbps)", "P=4 (Mbps)"],
        [
            ["Baseline (Plaintext)", "11,354.2", "31,833.1"],
            ["WireGuard (ChaCha20)", "773.4", "796.9"],
            ["IPsec (AES-128-GCM)", "509.4", "1,259.2"],
            ["IPsec (ChaCha20)", "409.8", "1,056.3"],
        ], font_size=12)
    add_bullets(s, 8.0, 4.2, 4.8, 2.6, [
        ("So công bằng (ChaCha20, P=1)", "WireGuard (773.4 Mbps) nhanh hơn IPsec ChaCha20 (409.8 Mbps) tới 1.89×."),
        ("Đa luồng (P=4)", "IPsec XFRM + AES-NI đạt 1,259 Mbps khi chạy 4 luồng TCP song song."),
    ], font_size=13)

    # 13. EXP-5B Handshake
    s = prs.slides.add_slide(blank)
    add_header(s, "11. EXP-5B: Độ trễ Thiết lập Kết nối (1-RTT vs. 2-RTT)", "Giả lập WAN trên inet với Base RTT = 41.28 ms (20 ms mỗi chiều)", 13)
    s.shapes.add_picture(str(CHARTS / "03_wan_handshake_rtt.png"), Inches(0.5), Inches(1.35), width=Inches(7.6))
    add_card(s, 8.3, 1.5, 4.5, 5.0, "Kết quả đo thực tế (3 lượt)", WG_BLUE, [
        ("WireGuard (Noise IK)", "42.46 ± 0.49 ms — chỉ cần 2 bản tin (1-RTT)."),
        ("IPsec (IKEv2)", "94.74 ± 0.72 ms — cần 4 bản tin (2-RTT)."),
        ("Tỷ lệ tốc độ", "WireGuard thiết lập nhanh hơn 2.23×."),
        ("Ý nghĩa thực tế", "Trên mạng WAN/4G trễ cao (100–200ms), 1-RTT giúp kết nối phản hồi gần như tức thì."),
    ])

    # 14. EXP-5C WAN Goodput
    s = prs.slides.add_slide(blank)
    add_header(s, "12. EXP-5C: WAN Goodput vs. Bandwidth (100 Mbps, 40 ms RTT)", "Chứng minh Bandwidth (100 Mbps) vs. Goodput thực tế (Ch. 1 & Lec. 8)", 14)
    s.shapes.add_picture(str(CHARTS / "04_wan_goodput_efficiency.png"), Inches(0.5), Inches(1.35), width=Inches(7.6))
    add_card(s, 8.3, 1.5, 4.5, 5.0, "Phân tích mạng WAN", IP_ORANGE, [
        ("WAN sạch (0% loss)", "Baseline 93.06 Mbps; IPsec 88.60 Mbps; WG 88.28 Mbps."),
        ("Khớp lý thuyết", "VPN hụt ~4.5% đúng bằng tỷ lệ header overhead (MTU 1420/1446)."),
        ("WAN nhiễu (0.5% loss)", "TCP Congestion Control kéo cả 3 xuống 5.7–8.7 Mbps."),
        ("Kết luận", "Trên WAN thực, băng thông & loss là nút cổ chai, hiệu năng WG và IPsec ngang nhau."),
    ])

    # 15. EXP-6 & EXP-7
    s = prs.slides.add_slide(blank)
    add_header(s, "13. EXP-6 & EXP-7: Roaming, Bảo mật Thực chiến & DNS Leak", "Kiểm chứng toàn diện các cơ chế vận hành thực tế", 15)
    add_table(s, 0.6, 1.35, 12.1, 4.2,
        ["Thí nghiệm", "WireGuard", "IPsec (strongSwan)", "Kết luận"],
        [
            ["EXP-6: Roaming (đổi IP WAN)", "2.5% loss (39/40 gói)", "75% loss (10/40, no-MOBIKE)", "WG tự học Endpoint mới < 0.5s"],
            ["7A: Stealth Port Scan", "0 phản hồi (UDP 51820)", "2 phản hồi (UDP 500)", "WG ẩn mình hoàn toàn trước port scan"],
            ["7B: Live Rekey (PFS)", "Tự động mỗi 120s", "swanctl --rekey đổi SPI", "Đổi khoá nóng thành công, 0 rớt ping"],
            ["7C: Anti-Spoofing ACL", "Chặn IP giả 10.99.0.2", "Chặn IP giả 10.99.0.2", "AllowedIPs & SPD đều ngăn giả mạo"],
            ["7D: DNS Leak (UDP 53)", "Split: lộ 3 gói | Tunnel: 0", "(Tương tự theo route/TS)", "Phải đẩy DNS qua tunnel tránh lộ tên miền"],
        ], font_size=12)

    # 15b. Wireshark Evidence: NAT-T & PMTUD
    s = prs.slides.add_slide(blank)
    add_header(s, "13b. Bằng chứng Wireshark: NAT-T (UDP 4500) & PMTUD (MTU 1420)", "Ảnh chụp thật từ nat_ipsec_natt.pcap và mtu_pmtud_icmp.pcap", 16)
    for x, cap, col, img in [
        (0.45, "EXP-3B: IPsec NAT-T (UDP 4500, 1102B frame)", IP_ORANGE, "ws_real_natt.png"),
        (6.75, "EXP-4A: ICMP Type 3 Code 4 (Frag Needed)", WG_BLUE, "ws_real_pmtud.png"),
    ]:
        lbl = s.shapes.add_textbox(Inches(x), Inches(1.25), Inches(6.1), Inches(0.35))
        lp = lbl.text_frame.paragraphs[0]
        lp.text = cap
        lp.alignment = PP_ALIGN.CENTER
        lp.font.bold = True
        lp.font.size = Pt(14)
        lp.font.color.rgb = col
        s.shapes.add_picture(str(HINH / img), Inches(x), Inches(1.65), width=Inches(6.1))
    add_notes(s, "Trái: ESP-in-UDP 4500 (+8B = 1088B IP / 1102B Eth). Phải: ICMP Destination unreachable (Fragmentation needed) báo MTU 1420.")

    # 15c. Wireshark Evidence: DNS Leak vs Tunnelled DNS
    s = prs.slides.add_slide(blank)
    add_header(s, "13c. Bằng chứng Wireshark: Split-Tunnel DNS Leak vs. Tunnelled DNS", "Ảnh chụp thật từ sec_dns_leak.pcap và sec_dns_tunnel.pcap (Lec. 9 — UDP 53)", 17)
    for x, cap, col, img in [
        (0.45, "Split-Tunnel: Lộ truy vấn 'vpnlab.hust.test'", RED, "ws_real_dns_leak.png"),
        (6.75, "Qua Tunnel: Chỉ thấy WireGuard (0 gói DNS)", GREEN, "ws_real_dns_tunnel.png"),
    ]:
        lbl = s.shapes.add_textbox(Inches(x), Inches(1.25), Inches(6.1), Inches(0.35))
        lp = lbl.text_frame.paragraphs[0]
        lp.text = cap
        lp.alignment = PP_ALIGN.CENTER
        lp.font.bold = True
        lp.font.size = Pt(14)
        lp.font.color.rgb = col
        s.shapes.add_picture(str(HINH / img), Inches(x), Inches(1.65), width=Inches(6.1))
    add_notes(s, "Trái: Truy vấn DNS ngoài tunnel bị lộ tên miền plaintext trên inet. Phải: Truy vấn DNS qua tunnel được mã hoá hoàn toàn.")

    # 16. Conclusion
    s = prs.slides.add_slide(blank)
    add_header(s, "14. Tổng kết & Khuyến nghị lựa chọn", "Không có giao thức tốt nhất tuyệt đối — tuỳ thuộc bài toán hạ tầng", 16)
    add_card(s, 0.6, 1.4, 5.9, 4.4, "Chọn WireGuard khi:", WG_BLUE, [
        ("Hạ tầng hiện đại", "Server Linux, Kubernetes, Mesh VPN (Tailscale/Netmaker)."),
        ("Ưu tiên đơn giản & nhanh", "8 dòng config, 1-RTT handshake, hiệu năng cao không cần AES-NI."),
        ("Di động & NAT", "Roaming mượt, qua NAT tự nhiên, stealth trước quét cổng."),
    ])
    add_card(s, 6.8, 1.4, 5.9, 4.4, "Chọn IPsec (IKEv2 + ESP) khi:", IP_ORANGE, [
        ("Tương thích doanh nghiệp", "Router Cisco/Juniper/FortiGate, AWS/Azure Site-to-Site VPN."),
        ("Yêu cầu xác thực cao", "Cần chứng chỉ PKI/X.509, LDAP/RADIUS/EAP, chuẩn IETF/FIPS."),
        ("Lưu ý triển khai", "Bắt buộc dùng ESP + NAT-T (UDP 4500) khi có NAT; không dùng AH."),
    ])
    tb = s.shapes.add_textbox(Inches(0.6), Inches(6.05), Inches(12.1), Inches(0.75))
    p = tb.text_frame.paragraphs[0]
    p.text = "Demo trực tiếp: sudo ./demo.sh  |  Tất cả mã nguồn, .pcap, CSV và biểu đồ tại vpnlab/"
    p.alignment = PP_ALIGN.CENTER
    p.font.bold = True
    p.font.size = Pt(15)
    p.font.color.rgb = NAVY

    # 17. Thank you / Q&A (Soft Rose Cover)
    s = prs.slides.add_slide(blank)
    bg = s.shapes.add_shape(MSO_SHAPE.RECTANGLE, Inches(0), Inches(0), Inches(13.333), Inches(7.5))
    bg.fill.solid()
    bg.fill.fore_color.rgb = COVER_BG
    bg.line.fill.background()
    tb = s.shapes.add_textbox(Inches(1.0), Inches(2.7), Inches(11.3), Inches(2.0))
    p = tb.text_frame.paragraphs[0]
    p.text = "Cảm ơn thầy cô và các bạn đã lắng nghe!"
    p.alignment = PP_ALIGN.CENTER
    p.font.size = Pt(38)
    p.font.bold = True
    p.font.color.rgb = NAVY
    p2 = tb.text_frame.add_paragraph()
    p2.space_before = Pt(18)
    p2.text = "Hỏi & Đáp (Q&A)"
    p2.alignment = PP_ALIGN.CENTER
    p2.font.size = Pt(24)
    p2.font.color.rgb = WG_BLUE

    # 18. Appendix: Real Terminal Outputs (wg show & swanctl --list-sas)
    s = prs.slides.add_slide(blank)
    add_header(s, "Dự phòng: Output thực tế từ Terminal (gwA)", "Trích trực tiếp từ quá trình chạy lab trên Ubuntu 26.04", 23)
    wg_term = (
        "$ sudo ip netns exec gwA wg show\n"
        "interface: wg0\n"
        "  public key: pcgnMMD72QM/QUiKvOOxOqOkTxyKF+FuCbLZnARn+yQ=\n"
        "  listening port: 51820\n"
        "peer: URXp5gDLlDzhjc1efi9tC/w2iZ132h443g58M8OoLzQ=\n"
        "  endpoint: 198.51.100.1:51820\n"
        "  allowed ips: 10.2.0.0/24, 10.255.0.2/32\n"
        "  latest handshake: 3 seconds ago\n"
        "  transfer: 476 B received, 532 B sent"
    )
    ipsec_term = (
        "$ sudo swanctl --list-sas\n"
        "site-to-site: #1, ESTABLISHED, IKEv2\n"
        "  local  'gwA.lab' @ 203.0.113.1[4500]\n"
        "  remote 'gwB.lab' @ 198.51.100.1[4500]\n"
        "  AES_GCM_16-128/PRF_HMAC_SHA2_256/ECP_256\n"
        "  lan-to-lan: #2, INSTALLED, TUNNEL, ESP:AES_GCM_16-128\n"
        "    in  cb199a86, 252 bytes, 3 packets\n"
        "    out c8af83f6, 252 bytes, 3 packets\n"
        "    local 10.1.0.0/24 === remote 10.2.0.0/24"
    )
    for cx, title, col, term in [
        (0.55, "WireGuard Status (wg show)", WG_BLUE, wg_term),
        (6.75, "IPsec SAs (swanctl --list-sas)", IP_ORANGE, ipsec_term),
    ]:
        card = s.shapes.add_shape(MSO_SHAPE.ROUNDED_RECTANGLE, Inches(cx), Inches(1.4), Inches(6.0), Inches(5.1))
        card.fill.solid()
        card.fill.fore_color.rgb = LIGHT_BG
        card.line.color.rgb = col
        ht = s.shapes.add_textbox(Inches(cx + 0.2), Inches(1.55), Inches(5.6), Inches(0.4))
        hp = ht.text_frame.paragraphs[0]
        hp.text = title
        hp.font.bold = True
        hp.font.size = Pt(15)
        hp.font.color.rgb = col
        ct = s.shapes.add_textbox(Inches(cx + 0.2), Inches(2.05), Inches(5.6), Inches(4.2))
        ct.text_frame.word_wrap = True
        cp = ct.text_frame.paragraphs[0]
        cp.text = term
        cp.font.name = "Consolas"
        cp.font.size = Pt(11)
        cp.font.color.rgb = NAVY

    prs.save(OUT_PPTX)
    return OUT_PPTX


if __name__ == "__main__":
    out = build_deck()
    print(f"Generated PowerPoint: {out} ({out.stat().st_size} bytes)")
