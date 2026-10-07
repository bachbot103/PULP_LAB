# KV260 v3: thử sửa timing từ checkpoint trước routing

Gói này dùng đúng Vivado 2022.2 và checkpoint `xilinx_kv260_pulpissimo_physopt.dcp` của lần chạy `kv260_impl_v3_20261005_163659`. Không cần tổng hợp/placement lại. Không sửa RTL FIR/HWPE hay các file project cũ. Physical optimization có thể thêm buffer LUT vào netlist đang mở để sửa hold; kết quả được ghi vào checkpoint mới.

## Vì sao thử cách này

Kết quả v3 đã routing xong, nhưng WNS = -3.893 ns và WHS = -5.269 ns. Các endpoint lỗi setup nằm trong nhóm JTAG → SoC. JTAG là clock bên ngoài, không có quan hệ pha đồng bộ với MMCM SoC. Mã `adbg_lint_biu.sv` giữ address/data khi chờ handshake; `dmi_cdc.sv` dùng `cdc_2phase_clearable`.

Gói áp dụng `set_max_delay -datapath_only` cho hai chiều JTAG ↔ SoC: giới hạn độ trễ dữ liệu bằng nửa chu kỳ clock nhanh hơn, hiện khoảng 31.2575 ns. Đây là budget thử nghiệm bảo thủ, không phải số đo adapter JTAG. Constraint bỏ kiểm tra hold dựa trên quan hệ pha không tồn tại, nhưng vẫn kiểm tra độ trễ lớn nhất của các đường dữ liệu đó. Không tạo `set_clock_groups` hoặc false path toàn bộ thiết kế.

Clock SoC và peripheral cùng xuất phát từ MMCM nên vẫn được kiểm tra đồng bộ. Crossing slow-clock chỉ được thêm max-delay tới D của tầng đầu bộ đồng bộ hai FF đã xác nhận. Sáu FF của bộ đồng bộ LINT/slow được gắn ASYNC_REG, các tầng sau vẫn được kiểm tra timing. CPU BUFGCE và các constraint I/O hiện tại giữ nguyên.

Các bit cấu hình legacy JTAG chưa có handshake đồng bộ như LINT/DMI. Khi chạy hardware, chỉ thay cấu hình này khi CPU halted/reset và giữ ổn định khi CPU chạy; bit clock bypass phải giữ 0, phù hợp case-analysis trong hook v3. Báo cáo CDC vẫn được xuất đầy đủ, không có waiver. Max-delay không tự chứng minh an toàn CDC, tính nhất quán bus, reset hay hành vi debug. Các cảnh báo CDC cấu hình/status và đường tới RAM cần tiếp tục xem xét.

V3 có nhiều hold violators khiến router thông báo tắt hold fixing (Route 35-514). Gói thử giảm các lỗi hold thật bằng `phys_opt_design -aggressive_hold_fix` trước khi chạy lại router bình thường. Chưa tắt cơ chế hold bailout của router trong lần thử này. Không đảm bảo lần thử sẽ đóng timing, đặc biệt các đường SoC ↔ peripheral, CPU clock gate, reset removal và QSPI vẫn phải được kiểm tra từ báo cáo mới.

## Lưu nguồn tool trên WSL

Tải ZIP vào `C:\PULP_LAB_RUN\kv260_timing_retry_v1.zip`. Chạy trong terminal **WSL/bash**, mỗi dòng là một lệnh đầy đủ:

```bash
mkdir -p "$HOME/PULP_LAB_WSL/pulpissimo/target/fpga/pulpissimo-kv260/timing_retry_v1"
unzip -n /mnt/c/PULP_LAB_RUN/kv260_timing_retry_v1.zip -d "$HOME/PULP_LAB_WSL/pulpissimo/target/fpga/pulpissimo-kv260/timing_retry_v1"
mkdir -p /mnt/c/PULP_LAB_RUN/kv260_tools/timing_retry_v1
cp -a "$HOME/PULP_LAB_WSL/pulpissimo/target/fpga/pulpissimo-kv260/timing_retry_v1/." /mnt/c/PULP_LAB_RUN/kv260_tools/timing_retry_v1/
```

Các file ZIP nằm trực tiếp ở thư mục gốc ZIP. Thư mục tool mới này không tự thêm constraint vào project v3 hoặc flow build chính. Nếu lần thử đạt yêu cầu, cần tích hợp constraint vào board target trên WSL để lần build từ đầu tái lập được; hãy xem kết quả trước khi tích hợp.

## Chạy trong Windows PowerShell

```powershell
$vivadoExe = 'D:\Vivado\2022.2\Vivado\2022.2\bin\vivado.bat'
$retryTcl = 'C:\PULP_LAB_RUN\kv260_tools\timing_retry_v1\retry_kv260_timing_2022_2.tcl'
$dcp = 'C:\PULP_LAB_RUN\kv260_impl_v3_20261005_163659\pulpissimo_kv260.runs\impl_1\xilinx_kv260_pulpissimo_physopt.dcp'
$out = 'C:\PULP_LAB_RUN\kv260_timing_retry_' + (Get-Date -Format 'yyyyMMdd_HHmmss')
if (-not (Test-Path -LiteralPath $vivadoExe -PathType Leaf)) { throw "Missing Vivado: $vivadoExe" }
if (-not (Test-Path -LiteralPath $retryTcl -PathType Leaf)) { throw "Missing script: $retryTcl" }
if (-not (Test-Path -LiteralPath $dcp -PathType Leaf)) { throw "Missing pre-route checkpoint: $dcp" }
& $vivadoExe -mode batch -source $retryTcl -nojournal -log "$out.log" -tclargs $dcp $out
if ($LASTEXITCODE -ne 0) { throw "Retry failed. Read $out.log before continuing." }
```

Không tạo trước thư mục `$out`: script chỉ nhận thư mục mới để tránh ghi đè. Khi chạy lại, chọn timestamp mới. Không dùng checkpoint `_routed.dcp`. Log đặt cạnh thư mục kết quả, giữ cả log nếu script dừng do lỗi.

## Xem và gửi kết quả

Trong cùng PowerShell sau khi chạy thành công:

```powershell
Get-Content -LiteralPath "$out\result.txt"
$reviewZip = "$out`_reports.zip"
Compress-Archive -Path "$out\reports", "$out\result.txt", "$out\retry_context.txt", "$out\applied_cdc_script.tcl", "$out.log" -DestinationPath $reviewZip
Write-Host $reviewZip
```

Gửi ZIP reports này để xem bước tiếp theo. Không cần gửi checkpoint lớn. Nếu command Vivado lỗi, gửi log `$out.log` trước; command đóng gói thành công ở trên chỉ dùng khi các file đã được tạo đầy đủ.

Các thư mục report cho phép phân biệt ảnh hưởng của constraint và tối ưu vật lý:

| Thư mục | Trạng thái |
| --- | --- |
| `00_original_placed` | Checkpoint v3 trước routing, constraint gốc |
| `01_cdc_constrained` | Đã áp dụng candidate CDC max-delay, chưa hold optimization |
| `02_hold_optimized` | Đã physical optimization để sửa hold, chưa routing |
| `03_routed` | Routing mới; có timing, CDC, DRC, methodology, route status và check_timing |

Baseline `00_original_placed` khác báo cáo routed v3 cũ vì lấy checkpoint trước routing; chỉ so sánh đúng giai đoạn. `result.txt` cho worst setup/hold slack của các đường được timing. WNS/WHS không âm chưa đủ kết luận thiết kế đạt: còn phải kiểm tra route hoàn chỉnh, DRC, CDC và các đường chưa được constrain, nhất là pad mux/peripheral. Các cảnh báo no_clock từ nhiều cone không tương đương số FF lỗi duy nhất.

Checkpoint mới cuối cùng: `$out\kv260_timing_retry_routed.dcp`. Có thể mở bằng GUI Vivado để xem netlist và timing, nhưng đây là checkpoint độc lập, không phải project `.xpr`. Script không tạo bitstream, không nạp board và không khởi tạo PS.

## Kiểm tra đã thực hiện khi chuẩn bị gói

Đã kiểm tra cú pháp Tcl, luồng gọi lệnh và các guard bằng interpreter có mock Vivado; đối chiếu tên clock, CPU buffer và tầng đồng bộ với source/report bạn gửi. Chưa chạy synthesis, physical optimization hoặc routing bằng Vivado thật tại đây. Kết quả trên máy Windows của bạn mới quyết định hiệu quả của lần thử.

Tài liệu AMD Vivado 2022.2:
- UG903, Constraining Asynchronous Signals: https://docs.amd.com/r/2022.2-English/ug903-vivado-using-constraints/Constraining-Asynchronous-Signals
- UG906, Matrix Color Coding (implicit hold false-path của max-delay datapath-only): https://docs.amd.com/r/2022.2-English/ug906-vivado-design-analysis/Matrix-Color-Coding
- UG904, phys_opt_design: https://docs.amd.com/r/2022.2-English/ug904-vivado-implementation/phys_opt_design
