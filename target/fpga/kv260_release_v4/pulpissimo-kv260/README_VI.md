# KV260 v4 — Hoàn tất task 37 với Vivado 2022.2

Gói chạy synthesis và implementation từ stage nguồn hiện có, xuất báo cáo,
kiểm tra điều kiện tạo bitstream rồi tạo `.bit`, `.bin` và hardware handoff
`.xsa`. Chưa nạp bo hoặc chạy phần mềm. Không cần kết nối KV260 ở bước này.

## Thay đổi và căn cứ

| Phần | V4 |
|---|---|
| Core, FIR XIFU, FIR-HWPE, controller và datapath | Không sửa |
| Padframe mux/regfile và leaf adapter | Giữ nguyên so với v3; không case-analysis pad |
| Boot straps | `00`, theo netlist tie-off trong `run.tcl` Zybo gốc |
| Clock bypass | Ba selector nối 0 trong bản clock adapter riêng cho KV260; phần cứng luôn dùng MMCM |
| SoC/peripheral CDC | Khôi phục `set_clock_groups -asynchronous` cho đúng cặp clock này như XDC exercise |
| JTAG CDC | Giữ max-delay datapath-only khoảng 31,26 ns mỗi hướng; không dùng JTAG blanket clock group |
| Slow-clock | Generated clock /256 ở Q của FF divider, thay vị trí sau buffer của v3 |
| Slow synchronizer | ASYNC_REG cho hai FF; false-path chỉ tới D tầng đầu, giữ timing tầng đầu → tầng hai |
| JTAG I/O | TDI/TMS lấy clock_fall như exercise; TCK ban đầu ≤1 MHz |
| Reset/UART ngoài bo | Giới hạn độ trễ datapath; không gán clock I/O đồng bộ giả |
| Hold | `phys_opt_design -aggressive_hold_fix` trước route |
| TCK buffer và package pins | Giữ nguyên v3 |

Đây là quyết định bám chính sách CDC exercise, không phải kết luận rằng cùng
nguồn MMCM thì hai clock thật sự độc lập về pha. Clock-group loại kiểm tra pha
SoC ↔ peripheral. Nó không chứng minh CDC an toàn và không sửa handshake.
Các CDC warning/critical vẫn nằm trong `routed_cdc_details.rpt`; không waiver.
Cặp clock JTAG ↔ SoC vẫn giữ ràng buộc độ trễ dữ liệu đã xem xét. `set_clock_groups`
cho JTAG sẽ ghi đè chúng, nên không chép nguyên toàn bộ clock group XDC gốc.

Bản clock adapter mới chỉ thay ba `.clk_sel_i` thành `1'b0`. Không đổi MMCM,
clock gate, divider hay các port. Script thay đúng file FPGA clock adapter
trong fileset project, kiểm tra file stage với reference trước khi thay. Không
sửa nguồn WSL/stage. Cần synthesis lại vì bootsel và clock adapter đổi phần cứng.

## Điều kiện tự tạo bitstream

- Design được route đầy đủ, không routing error.
- Không endpoint lỗi setup, hold, pulse width trong các đường được timing.
  Kiểm tra cả đường âm nhỏ hơn độ làm tròn của report.
- Không DRC Error/Critical Warning ở default và bitstream rule decks.
- Không `TIMING-13` và không thiếu clock/endpoint coverage ngoài hai nhóm
  HyperBus/camera được giữ trong netlist nhưng không nối ra bo.
- Parser không đọc đủ mọi entry coverage sẽ dừng, không suy đoán pass.

Các entry thuộc HyperBus/camera được liệt kê riêng trong
`clock_coverage_outside_scope.tsv`, KHÔNG bị false-path/waiver để làm sạch báo cáo.
Phạm vi ảnh lab: JTAG/debug, UART0, L2 nội bộ, CPU và FIR-HWPE. Không sử dụng
HyperBus/camera hoặc các ngoại vi ngoài bo chưa kiểm chứng trong task 39.
Ảnh này không phải full-peripheral/full-CDC signoff. Nếu cần sử dụng ngoại vi
khác, phải bổ sung review clock/CDC/I/O tương ứng trước khi chạy.

WNS=0 có thể do time borrowing ở regfile latch của HWPE; dùng cả số endpoint
vi phạm, hold và pulse width thay vì chỉ nhìn WNS. File gate lưu các số này.
Gói đã được kiểm tra Tcl bằng mock và parser với reports Vivado thật của v2.
Chưa chạy Vivado/STA/bitstream generation tại môi trường tạo gói này.

## Cài gói ở WSL và xuất sang Windows

Lưu ZIP thành `C:\PULP_LAB_RUN\kv260_board_target_v4.zip`.
Chạy nguyên khối trong WSL. Các thư mục v4 phải mới; nguồn v3 được giữ nguyên.

```bash
bash <<'BASH'
set -euo pipefail
release="$HOME/PULP_LAB_WSL/pulpissimo/target/fpga/kv260_release_v4"
win_target="/mnt/c/PULP_LAB_RUN/kv260_target_v4"
if [ -e "$release" ] || [ -e "$win_target" ]; then
    echo "Thu muc v4 da ton tai; khong ghi de. Dung ban v4 da giai nen hoac chon ten moi."
    exit 1
fi
python3 -m zipfile -e /mnt/c/PULP_LAB_RUN/kv260_board_target_v4.zip "$release"
cp -a "$release/pulpissimo-kv260" "$win_target"
echo "Da xuat target: C:\PULP_LAB_RUN\kv260_target_v4"
BASH
```

Stage `C:\PULP_LAB_RUN\kv260_stage` vẫn dùng nguyên. Không áp dụng thêm retry
hoặc padmode script vào project v4; toàn bộ constraint v4 nằm trong gói này.

## Chạy task 37 trong PowerShell

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File 'C:\PULP_LAB_RUN\kv260_target_v4\run_task37.ps1'
```

ExecutionPolicy ở đây chỉ có hiệu lực trong process PowerShell chạy script.
Không thay đổi policy hệ thống. Script mặc định dùng:

- Vivado: `D:\Vivado\2022.2\Vivado\2022.2\bin\vivado.bat`
- Stage: `C:\PULP_LAB_RUN\kv260_stage`
- Jobs: 4
- Kết quả: `C:\PULP_LAB_RUN\kv260_impl_v4_<timestamp>`

Có thể truyền `-VivadoExe`, `-StageDir`, `-OutputRoot`, `-Jobs` nếu cần.
Script đóng gói reports và log cả khi Vivado lỗi, tránh phải tự sắp thứ tự lệnh.
Nếu dừng sớm trước khi có reports, đọc/gửi log mà script in ra.

Thành công có `KV260_TASK37_BITSTREAM_DONE`, `BITSTREAM_GENERATED=1` và:

- `xilinx_kv260_pulpissimo.bit` — nạp PL ở task 38.
- `xilinx_kv260_pulpissimo.bin` — binary bitstream tương ứng.
- `pulpissimo_kv260.xsa` — hardware handoff PS để chuẩn bị khởi tạo clock/reset.
  XSA này không nhúng bitstream; file `.bit` được cấp riêng.
- `pulpissimo_kv260_routed.dcp` — checkpoint có constraint v4.
- `bitstream_gate.txt`, `reports/` và `<output>_reports.zip`.

Gửi `_reports.zip` sau lần chạy để kiểm tra trước task 38. Không nạp bo chỉ dựa
vào việc `.bit` được tạo: chưa kiểm tra carrier revision, đầu nối và PS init.
Task 38 cần khởi tạo PS để có PLCLK0/pl_resetn0 và dùng đúng đầu nối/adapters.
Task 39 bắt đầu bằng `task2_hello`, sau đó mới kiểm tra ứng dụng FIR.

## Hợp đồng clock/reset và pins

PS PLCLK0 yêu cầu 100 MHz (tần số thực từ preset được truyền sang clock wizard).
SoC yêu cầu 16 MHz, peripheral 10 MHz, slow khoảng 32.768 kHz. Ba bypass không
thể chọn nguồn khác trên target v4. Reset PULP = PS pl_resetn0 AND pulp_reset_n.
Core_type=3, USE_FPU=0, USE_HWPE=1, SIM_STDOUT=0. Boot ROM/stage giữ nguyên;
bootsel=00 kế thừa flow Zybo, chưa xác nhận hành vi boot thực tế trên KV260.
Legacy debug phải giữ cấu hình ổn định khi CPU chạy. TCK bước đầu tối đa 1 MHz.
TRST không assert/release trong lúc truyền; debugger release cách xa cạnh TCK.
UART bước đầu 115200, pad IO00=TX, IO01=RX do runtime chọn như target gốc.

| Cổng | PMOD logic theo XDC AMD | Package pin |
|---|---:|---|
| pulp_jtag_tms | 0 | H12 |
| pulp_jtag_tdi | 1 | E10 |
| pulp_jtag_tdo | 2 | D10 |
| pulp_jtag_trst_n | 3 | C11 |
| pulp_uart_tx_pad | 4 | B10 |
| pulp_jtag_tck | 5 | E12 |
| pulp_uart_rx_pad | 6 | D11 |
| pulp_reset_n | 7 | B11 |

LVCMOS33. PMOD logic không phải số chân connector; xác nhận schematic/chiều
đầu nối ở task 38. Board definition `1.4` không phải carrier revision vật lý.

## Tài liệu tham chiếu

- `reference/zyboz7_original.xdc` và `reference/zybo_run_original.tcl`: nguồn
  exercise bạn đã gửi, lưu nguyên để đối chiếu chính sách clock và bootsel.
- `reference/clock_gen_fpga_original.sv`: FPGA clock adapter gốc để kiểm tra stage.
- AMD UG835 2022.2: write_bitstream, report_timing_summary, write_hw_platform.
  https://docs.amd.com/r/2022.2-English/ug835-vivado-tcl-commands/write_bitstream
  https://docs.amd.com/r/2022.2-English/ug835-vivado-tcl-commands/report_timing_summary
  https://docs.amd.com/r/2022.2-English/ug835-vivado-tcl-commands/write_hw_platform
- AMD UG895 2022.2: DRC rule decks, gồm bitstream_checks.
  https://docs.amd.com/r/2022.2-English/ug895-vivado-system-level-design-entry/Selecting-DRC-Rules
- AMD UG903: asynchronous clock groups và thứ tự ưu tiên timing exceptions.
  https://docs.amd.com/r/2022.1-English/ug835-vivado-tcl-commands/set_clock_groups
