# Kiểm tra pad mode trên checkpoint KV260 đã routed

## Kết quả lần timing retry 20261005_204440

- Routing hoàn chỉnh: 63.294/63.294 routable nets, 0 routing errors.
- WHS +0.010 ns, THS 0, không còn endpoint vi phạm hold trong các đường được timing.
- WNS -3.772 ns, TNS -480.547 ns, 282 endpoint vi phạm setup, thuộc SoC → peripheral.
- 20 đường setup xấu nhất được xuất đều bắt đầu từ `u_pad_io18_mux_sel/q_reg[2]`, kết thúc trong QSPI. Chưa có danh sách đủ 282 endpoint để khẳng định mọi đường lỗi đều có cùng nguồn.
- Worst path: requirement 12.503 ns, data delay 18.553 ns; trong đó routing 16.156 ns và 7 LUT1. Đây là đường pad mux qua QSPI sau khi hold fixing; không phải bằng chứng RTL FIR/HWPE sai.
- Physical hold optimization thêm 1357 buffer LUT1. Router tiếp tục high-effort hold fixing và kết thúc không còn lỗi hold được timing.
- DRC default có 164 Warning/Advisory, không có Error/Critical Warning. Methodology vẫn có Critical Warning; không thể suy ra signoff từ DRC default.
- CDC LINT/slow đồng bộ đã chuyển từ thiếu ASYNC_REG sang thông tin synchronized. Các CDC unknown/non-FD khác vẫn cần kiểm tra theo protocol.

## Hai việc cần kiểm chứng

1. Pad `io02..io31` không có IOBUF trong wrapper KV260 hiện tại; input được nối logic 0. Thanh ghi pad mux vẫn tồn tại và mặc định 14 (GPIO). Nếu phần mềm không đổi các pad này, việc phân tích tất cả chức năng pad động là quá rộng so với ứng dụng dùng JTAG/UART. Gói thử case-analysis đúng các chế độ vận hành, không false-path toàn bộ peripheral.
2. Constraint slow-clock trước đó `-from [get_clocks pulp_slow_clk] -to first_stage/D` báo 0 endpoint coverage. Waveform slow-clock được sử dụng như dữ liệu tại input synchronizer; timing report cho source là output BUFGMUX. Gói sửa điểm bắt đầu thành chân O của `i_slow_clk_div/i_clk_bypass_mux/i_BUFGMUX`, tới đúng D tầng đầu. Không bỏ timing tầng đầu → tầng hai. Giới hạn candidate 31.257 ns được làm tròn xuống 1 ps. Constraint cũ không có tác dụng vẫn nằm trong checkpoint gốc; gói thêm constraint có điểm bắt đầu đúng và xuất coverage để kiểm chứng hiệu lực.

## Phạm vi của script

Chỉ mở checkpoint có sẵn, áp dụng constraint trong bộ nhớ để phân tích, ghi báo cáo rồi đóng design. Không ghi checkpoint, không đổi source RTL, không đổi project hoặc checkpoint đầu vào, không tổng hợp/optimization/routing, không tạo bitstream và không nạp hardware. Mỗi chế độ mở lại checkpoint gốc độc lập.

| Thư mục reports | Điều kiện STA |
| --- | --- |
| `00_retry_original` | Giữ nguyên kết quả retry và constraint hiện tại |
| `01_slow_pin_boundary` | Chỉ sửa slow-clock datapath boundary |
| `02_unused_pads_gpio` | Sửa slow boundary, io02..31 giữ 14; io00/io01 còn động |
| `03_reset_gpio` | Sửa slow boundary, cả 32 pad mux giữ 14, như trạng thái sau reset |
| `04_uart_runtime` | Sửa slow boundary, io00 giữ 57 (UART TX), io01 giữ 56 (UART RX), io02..31 giữ 14 |

Trước mọi case-analysis, script phải tìm đủ 192 FF mux select (32 pad × 6 bit), mỗi FF có một chân Q. Nếu khác netlist, script dừng để tránh constrain nhầm hoặc thiếu bit. `pad_case_analysis.tsv` ghi giá trị từng bit/pin đã áp dụng.

Case-analysis không lập trình thanh ghi pad mux và không ép phần cứng về giá trị đó. Nó mô tả điều kiện STA. Phần mềm/debugger phải giữ io02..31=14 nếu dùng kết quả của chế độ này; UART runtime phải chọn io00=57/io01=56. Chưa xác minh firmware đang dùng thực sự giữ những giá trị này. Chế độ reset và UART là hai trạng thái tĩnh, chưa chứng minh an toàn quá trình đổi mode. Chế độ `02_unused_pads_gpio` giữ io00/io01 động để phân biệt ảnh hưởng của việc cố định hai pad UART. Trước khi signoff cần kiểm tra startup, pad writes và bảo đảm peripheral không hoạt động trong thời gian đổi cấu hình.

## Cách chạy

Lưu ZIP vào `C:\PULP_LAB_RUN\kv260_padmode_review_v1.zip`. ZIP không có thư mục bọc ngoài.

Trong **WSL/bash**, lưu nguồn tool ở WSL rồi copy sang Windows:

```bash
mkdir -p "$HOME/PULP_LAB_WSL/pulpissimo/target/fpga/pulpissimo-kv260/padmode_review_v1"
unzip -n /mnt/c/PULP_LAB_RUN/kv260_padmode_review_v1.zip -d "$HOME/PULP_LAB_WSL/pulpissimo/target/fpga/pulpissimo-kv260/padmode_review_v1"
mkdir -p /mnt/c/PULP_LAB_RUN/kv260_tools/padmode_review_v1
cp -a "$HOME/PULP_LAB_WSL/pulpissimo/target/fpga/pulpissimo-kv260/padmode_review_v1/." /mnt/c/PULP_LAB_RUN/kv260_tools/padmode_review_v1/
```

Trong **Windows PowerShell**, từng dòng là một lệnh đầy đủ:

```powershell
$vivadoExe = 'D:\Vivado\2022.2\Vivado\2022.2\bin\vivado.bat'
$reviewTcl = 'C:\PULP_LAB_RUN\kv260_tools\padmode_review_v1\review_kv260_padmode_2022_2.tcl'
$dcp = 'C:\PULP_LAB_RUN\kv260_timing_retry_20261005_204440\kv260_timing_retry_routed.dcp'
$out = 'C:\PULP_LAB_RUN\kv260_padmode_review_' + (Get-Date -Format 'yyyyMMdd_HHmmss')
if (-not (Test-Path -LiteralPath $dcp -PathType Leaf)) { throw "Missing checkpoint: $dcp" }
if (-not (Test-Path -LiteralPath $reviewTcl -PathType Leaf)) { throw "Missing script: $reviewTcl" }
& $vivadoExe -mode batch -source $reviewTcl -nojournal -log "$out.log" -tclargs $dcp $out
if ($LASTEXITCODE -ne 0) { throw "Review failed. Read $out.log" }
```

Không tạo trước thư mục `$out`. Sau khi thành công, trong cùng PowerShell:

```powershell
Get-ChildItem -Path "$out\reports\*\result.txt" | ForEach-Object { Write-Host $_.Directory.Name; Get-Content -LiteralPath $_.FullName }
$reviewZip = "$out`_reports.zip"
Compress-Archive -Path "$out\reports", "$out\review_context.txt", "$out.log" -DestinationPath $reviewZip
Write-Host $reviewZip
```

Gửi ZIP reports mới. Nếu lỗi, gửi log `$out.log`. Không cần gửi DCP lớn. Không chạy lại timing retry 2 giờ để thực hiện bước kiểm tra này; script không gọi router.

## Đọc kết quả

Mỗi thư mục có timing summary, worst paths, exception coverage, result.txt và TSV danh sách setup endpoints lỗi (tối đa 10000, một worst path/endpoint). Hai chế độ `02` và `04` thêm CDC, check_timing, methodology, DRC và route status. Xem coverage của constraint slow pin → D mới, không chỉ giá trị WHS trong result.txt.

Ngay cả khi WNS/WHS không âm ở mode UART, vẫn phải kiểm tra coverage/CDC/no_clock, firmware pad writes và startup; không kết luận mọi chức năng padframe hoặc QSPI đạt timing. Nếu mode phù hợp còn lỗi setup thực sự, cần tối ưu lại implementation hoặc clock ở board target sau khi xem đường lỗi. Không sửa RTL exercise chỉ dựa trên các báo cáo này.

Đã kiểm tra cú pháp/luồng/guards bằng Tcl interpreter có mock Vivado. Chưa chạy Vivado thật để xác định hiệu quả của case-analysis hoặc coverage của slow pin constraint trên checkpoint người dùng.

Tài liệu AMD: https://docs.amd.com/r/en-US/ug903-vivado-using-constraints/Case-Analysis
Tcl timing paths 2022.2: https://docs.amd.com/r/2022.2-English/ug835-vivado-tcl-commands/get_timing_paths
