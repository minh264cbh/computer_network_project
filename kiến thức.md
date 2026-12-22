**Computer Network (Mạng máy tính)** — Hệ thống kết nối các thiết bị để trao đổi dữ liệu, tổ chức phân tầng từ mức vật lý đến ứng dụng.

* **Chapter 1: Concept of Computer Networks** — Nền tảng về nguồn gốc, kiến trúc, hiệu năng và các mô hình phân tầng mạng.
* **Lịch sử Internet:** Khởi nguồn từ mạng ARPA (9/1969).
* Các tổ chức tiên phong: ARPA (Advanced Research Project Agency), UCLA, SRI (Stanford Research Institute).
* Thành phần ban đầu: Mỗi máy tính (như Host Sigma 7) phải gắn với một bộ xử lý thông điệp giao tiếp (IMP - Interface Message Processor).


* **Kiến trúc mạng (Network Architecture):** Gồm 2 khía cạnh chính là Topology và Protocol.
* **Topology (Cấu trúc liên kết):** Cách các nút mạng nối với nhau (Bus, Ring, Star...).
* **Protocol (Giao thức):** Quy tắc giao tiếp giữa các nút, định nghĩa 3 yếu tố: định dạng bản tin (format), thứ tự gửi/nhận (order), và hành động khi nhận bản tin (action). Ví dụ: TCP, UDP, IP, HTTP, SSH, Ethernet.


* **Chuyển mạch gói (Packet Switching):** Cơ chế truyền dữ liệu theo từng gói.
* **Store and forward:** Switch chỉ chuyển tiếp gói tin sau khi đã nhận đủ toàn bộ gói.
* **Độ trễ xử lý ($d_{proc}$):** Thời gian switch kiểm tra lỗi và quyết định cổng ra (thường nhỏ hơn độ trễ truyền dẫn).


* **Hiệu năng mạng (Bandwidth vs. Throughput):**
* **Bandwidth (Băng thông - R):** Lượng dữ liệu tối đa có thể truyền trên một đơn vị thời gian qua liên kết (bps); trong viễn thông là $f_{max} - f_{min}$ (VD: cáp quang 1000 Mbps).
* **Throughput (Thông lượng):** Tốc độ truyền dữ liệu thực tế đạt được (bits/sec).


* **Mô hình phân tầng (OSI và TCP/IP):**
* **OSI (7 tầng):** Physical (truyền bit), Datalink (truyền giữa các nút nối trực tiếp), Network (định tuyến, chuyển tiếp), Transport (truyền giữa các ứng dụng), Session (đồng bộ, khôi phục), Presentation (mã hóa, nén, chuyển đổi dữ liệu), Application (hỗ trợ giao tiếp ứng dụng).
* **TCP/IP:** Gộp 3 tầng trên cùng của OSI (Application, Presentation, Session) thành 1 tầng **Application** (HTTP, FTP, SMTP...); các tầng dưới gồm Transport (TCP, UDP), Network (IP), Network Interface và Physical.




* **Chapter 2: Physical Layer (Tầng Vật lý)** — Đảm nhiệm việc truyền và nhận chuỗi bit thô qua môi trường truyền dẫn.
* **Mô hình hệ thống truyền thông dữ liệu:**
* Hệ thống nguồn (Source $\rightarrow$ Transmitter) $\rightarrow$ Hệ thống truyền dẫn (mạng WAN với các nút chuyển mạch hoặc mạng LAN) $\rightarrow$ Hệ thống đích (Receiver $\rightarrow$ Destination).
* Hệ thống truyền trực tiếp: Transmitter/Receiver $\leftrightarrow$ Medium $\leftrightarrow$ Amplifier/Repeater (1 hoặc nhiều bộ khuếch đại/lặp tín hiệu) $\leftrightarrow$ Medium $\leftrightarrow$ Transmitter/Receiver.


* **Môi trường truyền dẫn (Communication Media):**
* **Có dây (Wired media - cáp dẫn hướng tín hiệu):** Cáp xoắn đôi (Twisted Pair), Cáp đồng trục (Coaxial Cable), Cáp quang (Fiber Optics).
* **Không dây (Wireless media - không có cáp dẫn hướng):** Sóng vô tuyến (Radio), Hồng ngoại (Infrared), Ánh sáng (Light)...




* **Chapter 3: Datalink Layer (Tầng Liên kết dữ liệu)** — Quản lý việc truyền dữ liệu tin cậy giữa các nút mạng liền kề.
* **Đóng khung (Framing - VD khung HDLC):**
* Cấu trúc khung: Flag (8 bit) | Address (8 bit, mở rộng được) | Control (8 hoặc 16 bit) | Information (độ dài thay đổi) | FCS (16 hoặc 32 bit) | Flag (8 bit).
* Phân loại trường Control: Khung I (Information), Khung S (Supervisory), Khung U (Unnumbered).


* **Điều khiển truy cập môi trường (Media Access Control - MAC):**
* Bắt buộc sử dụng khi nhiều nút mạng dùng chung một môi trường truyền dẫn để tránh xung đột.


* **Điều khiển luồng (Flow Control):**
* Điều tiết tốc độ gửi của bên phát để bên nhận không bị quá tải bộ đệm.


* **Kiểm soát lỗi (Error Control):**
* Phát hiện và sửa lỗi bit trong quá trình truyền bằng các kỹ thuật như: Parity check, Checksum, CRC check.




* **Chapter 4: Network Layer (Tầng Mạng)** — Định tuyến và chuyển tiếp gói tin giữa các mạng khác nhau từ nguồn đến đích.
* **Định tuyến và Chuyển tiếp (Routing & Forwarding):**
* **Routing protocol:** Giao thức xác định đường đi ngắn nhất giữa hai bên giao tiếp.
* **Forwarding table (Bảng chuyển tiếp):** Ánh xạ địa chỉ đích (`net. address / net.mask`) sang cổng ra (`outgoing port`) để đẩy gói tin đi.


* **Chuyển đổi địa chỉ mạng (Dynamic NAT / PAT):**
* Router dùng **NAT Table** để ánh xạ cặp `Inside IP:Port` (mạng LAN, VD: `10.0.0.31:6000`) sang `Outside IP:Port` (mạng Internet, VD: `202.191.56.15:2001`) và ngược lại khi có gói tin phản hồi.


* **Giao thức phân giải địa chỉ (ARP - Address Resolution Protocol):**
* Chức năng: Tìm địa chỉ MAC (định danh tầng liên kết dữ liệu) của một nút mạng khi đã biết địa chỉ IP của nó.




* **Lecture 8: Transport Layer (Tầng Giao vận)** — Thiết lập giao tiếp đầu-cuối (end-to-end) giữa các tiến trình ứng dụng.
* **Giao thức TCP (Transmission Control Protocol):**
* **Đặc điểm cốt lõi:** Hướng kết nối (Connection-oriented) dùng bắt tay 3 bước (3-step handshake); truyền luồng byte tin cậy (reliable byte stream); dùng bộ đệm (buffer) và truyền kiểu ống dẫn (pipeline) để tăng hiệu năng.
* **Cơ chế kiểm soát:** Điều khiển luồng (Flow control) bằng cửa sổ trượt (Sliding windows) và Điều khiển tắc nghẽn (Congestion control) để phát hiện và xử lý nghẽn mạng.
* **Cấu trúc TCP Segment (độ rộng 32 bit):** Gồm Source Port #, Dest Port #, Sequence Number, Acknowledgement Number, Header length, các cờ (URG, ACK...), và Receive window.




* **Lecture 9: Application Layer (Tầng Ứng dụng)** — Cung cấp giao thức giao tiếp trực tiếp cho các ứng dụng người dùng.
* **Hệ thống phân giải tên miền (DNS - Domain Name Resolution):**
* **Đặc điểm:** Hoạt động theo mô hình Client/Server ở tầng Ứng dụng, sử dụng giao thức vận chuyển UDP/TCP tại **cổng 53**.
* **Chế độ phân giải:** Truy vấn đệ quy (Recursive Query) và Truy vấn lặp (Iterative/Interactive Query).
* **Cấu trúc bản tin DNS (dùng chung cho Query và Reply):** Gồm Identification (ID khớp yêu cầu và phản hồi), Flags, các bộ đếm (#Question, #Answer RRs, #Authority RRs, #Additional RRs) và 4 phần nội dung tương ứng (QUESTION, ANSWER, AUTHORITY, ADDITIONAL).



