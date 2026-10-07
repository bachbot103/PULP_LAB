# Padmode review v2: loại path segmentation ở slow-clock

## Kết quả thực tế từ padmode review 20261005_230356

| Chế độ | WNS ns | WHS ns | Endpoint lỗi setup |
| --- | ---: | ---: | ---: |
| Retry gốc | -3.772 | +0.010 | 282 |
| Chỉ đổi slow boundary theo v1 | -3.772 | +0.010 | 282 |
| io02..31 cố định GPIO, io00/01 còn động | -2.332 | +0.010 | 79 |
| Tất cả pad giữ GPIO sau reset | 0.000 | +0.010 | 0 |
| UART io00=57 / io01=56; còn lại GPIO | 0.000 | +0.010 | 0 |

Danh sách đủ 282 endpoint lỗi có nguồn:
- io18 mux bit2: 244 endpoint;
- io19 mux bit4: 21 endpoint;
- io17 mux bit5: 9 endpoint;
- io03 mux bit0: 8 endpoint.

274 endpoint kết thúc ở QSPI, 8 ở peripheral khác. Khi chỉ giữ io02..31 ở GPIO, 79 endpoint lỗi còn lại đều bắt đầu ở mux io00. Điều này xác nhận các lỗi setup đã thấy phụ thuộc chế độ pad, chưa cần sửa RTL FIR/HWPE từ bằng chứng này. Không kết luận tất cả chức năng pad/peripheral đều đạt.

## Sửa constraint slow-clock

v1 đã bao phủ 1 endpoint nhưng tạo TIMING-13: output BUFGMUX/O không phải startpoint hợp lệ cho max-delay này, khiến path segmentation. Không dùng constraint đó làm constraint cuối cùng.

v2 mở lại checkpoint `kv260_timing_retry_routed.dcp` GỐC (chưa chứa constraint v1) rồi chỉ áp dụng:

```tcl
set_false_path -to <D của i_ref_clk_sync/i_pulp_sync/r_reg_reg[0]>
```

Đây là tầng đầu của bộ đồng bộ hai FF đã kiểm tra trong source. Waveform slow-clock đi vào như dữ liệu bất đồng bộ. Miễn setup/hold tới đúng D tầng đầu; không miễn timing tầng đầu → tầng hai, không cắt các đường clock khác và không tạo điểm bắt đầu ở logic tổ hợp. Khác với JTAG bundled data, đây là một tín hiệu đơn bit vào synchronizer, không cần áp budget bus 31 ns. Nó gần ý đồ xử lý bất đồng bộ của XDC Zybo gốc nhưng hẹp hơn việc cắt cả nhóm clock.

v2 không thay đổi constraint JTAG hiện có trong checkpoint và không thêm clock group SoC/peripheral. Script xuất exception coverage và methodology để kiểm tra trên Vivado thật rằng exception bao phủ đúng một endpoint và không còn TIMING-13 do slow BUFGMUX/O.

## Phạm vi

Chỉ phân tích trong bộ nhớ, không ghi checkpoint, không sửa RTL/project/input DCP, không synthesis, optimization, routing, bitstream hoặc truy cập hardware. Mỗi stage mở lại input DCP độc lập.

Các stage: `00_retry_original`, `01_slow_first_stage_exception`, `02_unused_pads_gpio`, `03_reset_gpio`, `04_uart_runtime`. Mỗi stage có timing summary, setup/hold paths, clock interaction, exception coverage, danh sách endpoint setup lỗi và result.txt. Stage 02/04 thêm CDC, DRC, methodology, check_timing và route status.

Cấu hình được xác nhận từ nguồn padframe: mux select 6 bit; reset=14 (GPIO), UART TX=57 và RX=56. Case-analysis không lập trình thanh ghi phần cứng. Firmware phải giữ io02..31 ở GPIO và io00/io01 đúng UART khi áp dụng kết quả runtime. Hai mode tĩnh không thay thế kiểm tra quá trình startup/đổi mode. Chưa có test.c/Makefile/startup thực tế để xác minh điều kiện đó.

Báo cáo UART v1 vẫn có 986 no_clock (985 ở HyperBus không đưa ra chân board và 1 trong slow divider), 3692 unconstrained internal endpoint và thiếu I/O delay UART/reset. Không bỏ các cảnh báo này tự động; cần phân loại theo phạm vi JTAG/UART ứng dụng. Bootsel cũng cần đối chiếu: run.tcl Zybo buộc 00, wrapper KV260 v3 dùng 11. v2 không thay đổi bootsel hoặc phần cứng.

## Chạy v2

Lưu ZIP `C:\PULP_LAB_RUN\kv260_padmode_review_v2.zip`. Trong **WSL/bash**:

```bash
mkdir -p "$HOME/PULP_LAB_WSL/pulpissimo/target/fpga/pulpissimo-kv260/padmode_review_v2"
unzip -n /mnt/c/PULP_LAB_RUN/kv260_padmode_review_v2.zip -d "$HOME/PULP_LAB_WSL/pulpissimo/target/fpga/pulpissimo-kv260/padmode_review_v2"
mkdir -p /mnt/c/PULP_LAB_RUN/kv260_tools/padmode_review_v2
cp -a "$HOME/PULP_LAB_WSL/pulpissimo/target/fpga/pulpissimo-kv260/padmode_review_v2/." /mnt/c/PULP_LAB_RUN/kv260_tools/padmode_review_v2/
```

Trong **Windows PowerShell**, mỗi dòng là một lệnh đầy đủ:

```powershell
$vivadoExe = 'D:\Vivado\2022.2\Vivado\2022.2\bin\vivado.bat'
$reviewTcl = 'C:\PULP_LAB_RUN\kv260_tools\padmode_review_v2\review_kv260_padmode_2022_2.tcl'
$dcp = 'C:\PULP_LAB_RUN\kv260_timing_retry_20261005_204440\kv260_timing_retry_routed.dcp'
$out = 'C:\PULP_LAB_RUN\kv260_padmode_review_v2_' + (Get-Date -Format 'yyyyMMdd_HHmmss')
if (-not (Test-Path -LiteralPath $dcp -PathType Leaf)) { throw "Missing checkpoint: $dcp" }
if (-not (Test-Path -LiteralPath $reviewTcl -PathType Leaf)) { throw "Missing script: $reviewTcl" }
& $vivadoExe -mode batch -source $reviewTcl -nojournal -log "$out.log" -tclargs $dcp $out
if ($LASTEXITCODE -ne 0) { throw "Review failed. Read $out.log" }
```

Không tạo trước `$out`. Sau khi thành công:

```powershell
Get-ChildItem -Path "$out\reports\*\result.txt" | ForEach-Object { Write-Host $_.Directory.Name; Get-Content -LiteralPath $_.FullName }
$reviewZip = "$out`_reports.zip"
Compress-Archive -Path "$out\reports", "$out\review_context.txt", "$out.log" -DestinationPath $reviewZip
Write-Host $reviewZip
```

Gửi ZIP reports v2 và file test.c + Makefile của chương trình FIR định chạy trên FPGA. Nếu có script tự cấu hình UART/pad trong debugger, gửi cả script đó. Chỉ sau khi kiểm tra constraint và firmware mới tích hợp các mode vào board target chính thức; không tạo bitstream bằng cách bỏ qua lỗi hoặc hạ severity.

Đã kiểm tra Tcl syntax, mode bitmaps và guards bằng mock. Chưa chạy Vivado thật cho v2. Không cần cắm board ở bước này.

AMD UG903 về path segmentation: https://docs.amd.com/r/2021.2-English/ug903-vivado-using-constraints/Path-Segmentation
