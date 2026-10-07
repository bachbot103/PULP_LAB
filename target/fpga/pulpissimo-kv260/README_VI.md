# Target KV260 v3 — Vivado 2022.2

Gói tích hợp để chạy synthesis toàn thiết kế rồi implementation đến route_design.
Dùng stage nguồn C:\PULP_LAB_RUN\kv260_stage hiện có. Không áp dụng các gói sửa
RTL trước đây; không chỉnh fc_hwpe, fir_ctrl, fir_top hay FIR XIFU.

## Sửa lỗi placement của bản v2

Log kv260_impl_v2_20261005_153857.log xác nhận PS clock = 99999001 Hz,
synth_1 Complete và opt_design hoàn tất. place_design chưa chạy vì PLHDIO-3:
pulp_jtag_tck từ bank HDIO nối trực tiếp tới BUFGCTRL/BUFGCE_DIV.

Bản v3 thêm i_jtag_clk_buf (BUFGCE, CE=1, DONT_TOUCH=TRUE) trong wrapper
xilinx_kv260_pulpissimo.sv. Đường TCK: chân PMOD E12 -> IBUF do Vivado suy diễn
-> BUFGCE -> pad_jtag_tck của PULP -> các clock mux bên trong.
Không đổi chân E12, không thêm clock mới hay thay budget JTAG; create_clock
ở cổng pulp_jtag_tck trong XDC vẫn truyền qua buffer. Không hạ severity DRC.

So với v2, chỉ wrapper có thay đổi phần cứng. Tcl build đổi nhãn revision thành 3;
PS clock Tcl, hook timing, pad adapter, XDC và toàn bộ RTL exercise giữ nguyên.
Lỗi clock BD của v1 đã được sửa ở v2 và được giữ trong v3.

Để nguồn WSL đồng nhất, sao lưu target hiện có, giải nén v3 vào target/fpga
rồi xuất target sang thư mục Windows mới. Project v2 vẫn được giữ để đối chiếu.
Việc thêm buffer cần chạy synthesis lại, sau đó script tự chạy implementation.

## Cấu hình

- Part xck26-sfvc784-2LV-c; board definition xilinx.com:kv260_som:part0:1.4.
  1.4 là phiên bản board definition, không phải revision carrier card vật lý.
- Top xilinx_kv260_pulpissimo: CV32E40X, FPU tắt, HWPE bật, SIM_STDOUT tắt.
- Zynq UltraScale+ PS dùng SOM preset, yêu cầu PLCLK0 100 MHz và xuất pl_resetn0.
  Tần số thực tế được đọc từ CONFIG.FREQ_HZ của chân PS, sao chép sang cổng BD
  và dùng làm PRIM_IN_FREQ cho cả hai Clocking Wizard.
  PS không trao đổi dữ liệu với PULP; PULP dùng L2 nội bộ.
- Clocking Wizard giữ 16 MHz / 10 MHz và khoảng 32.768 kHz sau divider /256.
- Hai bootsel đều bằng 1, tương ứng trạng thái pull-up của wrapper Zybo gốc.
- Reset PULP = pl_resetn0 AND pulp_reset_n. TRST có chân PMOD riêng.

## Phạm vi lớp nối pad riêng cho FPGA

Target dùng kv260_padframe_pads.sv thay cho đúng một file leaf vật lý
pulpissimo_padframe_all_pads_pads.sv trong fileset Vivado. File gốc vẫn nằm
nguyên trong WSL và stage; script không ghi vào chúng.

Lớp riêng có cùng cổng/struct với leaf bạn gửi. Clock/reset/bootsel nối nội bộ;
JTAG nối tới chân top; riêng TCK đi qua BUFGCE trong wrapper.
Chỉ pad_io00/01 giữ IOBUF để đưa ra PMOD.
Đầu vào HyperBus và pad_io02..31 không dùng được gán 0, đầu ra tương ứng không
đưa ra chân bo. Regfile và muxer padframe gốc được giữ để SDK cấu hình UART.
Đây là cấu hình tối thiểu JTAG/UART, không hỗ trợ HyperBus hoặc 30 GPIO còn lại.

UART chưa được chọn ngay sau reset: mux_sel reset về GPIO. Nguồn padframe đã
gửi xác nhận UART0 RX có mux_sel=56 và TX=57. Ứng dụng/SDK cần chọn
pad_io00 -> UART0 TX, pad_io01 -> UART0 RX. Gói này không thay phần mềm.

## PMOD — nhãn logic theo XDC AMD

| Cổng top | PMOD logic | Package pin |
|---|---:|---|
| pulp_jtag_tms | 0 | H12 |
| pulp_jtag_tdi | 1 | E10 |
| pulp_jtag_tdo | 2 | D10 |
| pulp_jtag_trst_n | 3 | C11 |
| pulp_uart_tx_pad / pad_io00 | 4 | B10 |
| pulp_jtag_tck | 5 | E12 |
| pulp_uart_rx_pad / pad_io01 | 6 | D11 |
| pulp_reset_n | 7 | B11 |

Tất cả LVCMOS33, theo hai XDC AMD/Xilinx chính thức liệt kê bên dưới.
Nhãn PMOD logic không phải số chân vật lý trên connector. Chưa có revision/ảnh
carrier card của bạn; cần đối chiếu schematic và chiều connector trước khi
đấu dây/nạp xuống bo. E12 là chân HDGC trong XDC tham chiếu.

## Đặt target trong WSL, xuất sang Windows

Lưu ZIP C:\PULP_LAB_RUN\kv260_board_target_v3.zip. Trong Ubuntu/WSL,
kiểm tra thư mục target/fpga/pulpissimo-kv260 chưa có dữ liệu riêng trước khi
giải nén. Gói chỉ tạo target KV260 mới:

```bash
cp -a "$HOME/PULP_LAB_WSL/pulpissimo/target/fpga/pulpissimo-kv260" "$HOME/PULP_LAB_WSL/kv260_target_backup_$(date +%Y%m%d_%H%M%S)"
python3 -m zipfile -e /mnt/c/PULP_LAB_RUN/kv260_board_target_v3.zip "$HOME/PULP_LAB_WSL/pulpissimo/target/fpga"
test ! -e /mnt/c/PULP_LAB_RUN/kv260_target_v3 && cp -a "$HOME/PULP_LAB_WSL/pulpissimo/target/fpga/pulpissimo-kv260" /mnt/c/PULP_LAB_RUN/kv260_target_v3
```

Nếu kv260_target_v3 đã tồn tại, lệnh cp không chạy. Chọn tên mới nếu cần.
Thay đổi target sau này thực hiện trong WSL rồi xuất lại sang Windows.
Stage RTL hiện tại vẫn dùng nguyên vì không sửa RTL exercise.

## Chạy trong PowerShell Windows

```powershell
$vivadoExe = 'D:\Vivado\2022.2\Vivado\2022.2\bin\vivado.bat'
$targetTcl = 'C:\PULP_LAB_RUN\kv260_target_v3\tcl\build_kv260_2022_2.tcl'
$stageDir = 'C:\PULP_LAB_RUN\kv260_stage'
$implDir = 'C:\PULP_LAB_RUN\kv260_impl_v3_' + (Get-Date -Format 'yyyyMMdd_HHmmss')
& $vivadoExe -mode batch -source $targetTcl -nojournal -log "$implDir.log" -tclargs $stageDir $implDir 4
```

Script tạo project mới pulpissimo_kv260.xpr, chạy synth_1 rồi impl_1 đến
route_design. Synthesis được chạy lại vì wrapper thêm BUFGCE cho TCK;
checkpoint OOC cũ vẫn được giữ nguyên. Không chạy make/update-ips hoặc đổi
dependency. Không tạo bitstream và không kết nối/nạp bo.

Thành công về thao tác route có marker KV260_IMPLEMENTATION_ROUTE_DONE.
Marker này không có nghĩa timing đã đạt hoặc thiết kế đã chạy trên phần cứng.

## Reports cần gửi lại

- Log $implDir.log; nếu run lỗi, thêm pulpissimo_kv260.runs/synth_1/runme.log
  hoặc pulpissimo_kv260.runs/impl_1/runme.log tương ứng.
- reports/routed_timing_summary.rpt, routed_drc.rpt, routed_route_status.rpt.
- reports/routed_clocks.rpt, routed_clock_interaction.rpt, routed_cdc.rpt.

Có thể mở GUI sau khi batch kết thúc:

```powershell
& $vivadoExe -mode gui "$implDir\pulpissimo_kv260.xpr"
```

## Clock constraints và giới hạn

Hook pre-opt chọn chế độ clock cố định: legacy JTAG clock bypass phải bằng 0
trong phần mềm điều khiển debug. Chế độ bypass khác chưa được phân tích.
Hook thêm generated clock /256 dùng -add, giữ quan hệ clock 16 MHz/10 MHz.
Không dùng global false path hoặc cắt tất cả clock group để che timing.

JTAG contract khởi đầu: TCK <= 1 MHz, budget vào/ra 20 ns. Cần điều chỉnh
theo adapter thực tế trước khi kết luận timing giao tiếp đạt.
UART asynchronous và reset/CDC được để hiện trong reports. Vì vậy reports có
thể còn unconstrained paths và CDC warnings cần xem xét; đây là lần route đầu,
không phải bộ constraint đã hoàn tất sign-off. Kiểm tra WNS/WHS, unconstrained,
DRC và routing cùng nhau trước khi quyết định tạo bitstream.

Khi chạy phần cứng, PS phải được khởi tạo clock/reset; nạp riêng bitstream
không bảo đảm PLCLK0 hoạt động. XSDB 2022.2 bạn đã có sẽ được xem xét cho bước
khởi tạo PS sau khi implementation được review. Cổng FTDI J4 nạp Zynq; đường
JTAG CPU PULP trong target v3 nằm trên PMOD và cần adapter ngoài khi debug.

## Kiểm chứng gói

Xem validation.txt. Đã kiểm tra HDL adapter/wrapper với package thật và cổng
PULP top bạn gửi; PS/IOBUF/BUFGCE được thay bằng stub trong phép kiểm tra này.
Môi trường tạo gói không có Vivado; cần chạy lệnh trên máy Windows để kiểm
chứng board preset, IP, hierarchy, synthesis và placement/routing thật.

## Nguồn sơ đồ chân và workflow

- https://github.com/Xilinx/Kria-PYNQ/blob/main/kv260/base/vivado/constraints/base.xdc
- https://github.com/Xilinx/kria-vitis-platforms/blob/60c3f54f72aa9fec83abfef6738465ae72dbe26d/kv260/platforms/kv260_bist/xdc/pin.xdc
- https://github.com/Xilinx/kria-vitis-platforms/blob/60c3f54f72aa9fec83abfef6738465ae72dbe26d/kv260/platforms/kv260_bist/scripts/config_bd.tcl
- https://docs.amd.com/r/2022.2-English/ug939-vivado-designing-with-ip-tutorial/Step-8-Launch-Synthesis-and-Implementation
- https://docs.amd.com/r/2022.2-English/ug938-vivado-design-analysis-closure-tutorial/Step-1-Creating-Intelligent-Design-Runs

- https://docs.amd.com/r/en-US/ug572-ultrascale-clocking/Global-Clock-Inputs
- https://docs.amd.com/r/2022.2-English/ug974-vivado-ultrascale-libraries/BUFGCE
