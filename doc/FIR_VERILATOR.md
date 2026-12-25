# Chạy FIR HWPE bằng Verilator trên Ubuntu và WSL2

Dùng nhánh `ubuntu-verilator-fir` cho FIR độc lập. Mọi lệnh bên dưới chạy trong Bash ở thư mục gốc repo sau khi clone. Các target Verilator đã nằm trong [verilator.mk](../working_dir/fir-hwpe/verilator.mk). Không cần áp lại patch hay kích hoạt môi trường Questa trên Windows.

**Mốc kiểm tra trên Ubuntu 24.04 x86-64** — `tb_fir_datapath` đã kiểm tra 512 mẫu và kết thúc tại 698 ns. Chưa có kết quả xác nhận cho `tb_fir_buffer_datapath`. Firmware RV32 đã tạo được và `tb_fir_top` đã build được, nhưng mô phỏng có VCD bị timeout sau 60 giây thực (exit 124). Chưa xác định nguyên nhân.

## 1. Chuẩn bị một lần

Dùng Git, Python 3, GNU Make, g++ hỗ trợ C++20, GNU timeout, tar và xz trên Linux. Trên WSL2, mở terminal Ubuntu và đặt repo trong thư mục home của Linux. Chọn đường dẫn không có khoảng trắng. Nếu đã clone đúng nhánh, chỉ cần vào thư mục đó.

```bash
cd "$HOME"
git clone --branch ubuntu-verilator-fir https://github.com/bachbot103/PULP_LAB.git PULP_LAB_ubuntu
cd "$HOME/PULP_LAB_ubuntu"
git status --short --branch
```

Môi trường tham chiếu dùng Git 2.43, g++ 13, [Bender 0.32.1](https://github.com/pulp-platform/bender/releases/tag/v0.32.1) và Verilator 5.055 devel (`v5.054-497-g35a5fbb50`) từ [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build/releases). GTKWave chỉ cần để xem sóng. Phiên bản Verilator trong các bản phát hành khác có thể khác.

Nếu thiếu Verilator, giải nén gói OSS CAD Suite Linux x64 vào `~/formal-tools` để có `~/formal-tools/oss-cad-suite/environment`. Nếu thiếu Bender, tải [gói Linux x64](https://github.com/pulp-platform/bender/releases/download/v0.32.1/bender-x86_64-unknown-linux-gnu.tar.xz) vào `~/Downloads` của Linux. Dùng đoạn dưới để kiểm tra và cài mới trong home. Nếu thư mục đích đã tồn tại, kiểm tra phiên bản đang có trước.

```bash
(
  set -eu
  archive="$HOME/Downloads/bender-x86_64-unknown-linux-gnu.tar.xz"
  echo "59a36723b056a06b266dc68d4ceedcd0aa17a1c096e8c2ea512af264ff6a13f6  $archive" | sha256sum -c -
  test ! -e "$HOME/tools/bender/bender-x86_64-unknown-linux-gnu"
  mkdir -p "$HOME/tools/bender"
  tar -xJf "$archive" -C "$HOME/tools/bender"
)
```

## 2. Mở terminal mới

Đổi lệnh `cd` nếu đặt repo ở nơi khác. Nếu dùng các công cụ đã có trên PATH, bỏ qua các dòng tương ứng. Biến `BENDER_DB_DIR` dưới đây dành cho bản clone mới và giúp script dùng cache của chính repo.

```bash
cd "$HOME/PULP_LAB_ubuntu"
if [ -f "$HOME/formal-tools/oss-cad-suite/environment" ]; then
  source "$HOME/formal-tools/oss-cad-suite/environment"
fi
export PATH="$HOME/tools/bender/bender-x86_64-unknown-linux-gnu:$PATH"
export BENDER_DB_DIR="$PWD/.bender"
for tool in git python3 make g++ timeout bender verilator; do
  command -v "$tool" || echo "Thiếu $tool"
done
bender --version
verilator --version
```

Khi mở bản clone mới có kết nối mạng, lấy các IP theo `Bender.lock` ở gốc repo. Dừng nếu checkout lỗi hoặc lock thay đổi ngoài dự kiến. Tránh chạy `bender update` khi muốn tái hiện đúng phiên bản.

```bash
bender checkout && git diff --exit-code HEAD -- Bender.lock
```

Các target Make gọi `bender --local`. Nếu một IP còn thiếu trong cache, chạy lại bước checkout ở gốc repo. Trên máy đã cấu hình cache dùng chung, giữ giá trị `BENDER_DB_DIR` cũ thay vì đặt lại.

## 3. Kiểm tra datapath trước

Hai testbench đầu dùng dữ liệu trong `working_dir/fir-hwpe/stimuli`. Có thể chạy chúng trước khi cài trình biên dịch RISC-V.

```bash
make -C working_dir/fir-hwpe verilator-lint TESTBENCH=tb_fir_datapath
make -C working_dir/fir-hwpe verilator-run TESTBENCH=tb_fir_datapath P_STALL_GEN=0.1 P_STALL_RECV=0.1 WAVE=1
make -C working_dir/fir-hwpe verilator-run TESTBENCH=tb_fir_buffer_datapath WAVE=0
```

Mỗi lượt thành công phải có `FIR_CHECKED=512`, `Testbench: Test finished.` và `FIR_PASS` kèm tên testbench trên terminal. Dùng lệnh sau để mở VCD của datapath khi có giao diện đồ họa.

```bash
make -C working_dir/fir-hwpe verilator-wave TESTBENCH=tb_fir_datapath
```

## 4. Tạo firmware cho tb_fir_top

[Script RV32](../scripts/PULP_FIR_RV32.py) mặc định tìm `~/Documents/PULP_LAB`. Luôn truyền `--root "$PWD"` từ gốc repo để chọn đúng bản clone. `--check` chỉ thử các compiler đã có. Nếu chưa có compiler tương thích, bước này báo `STOP` và có thể tiếp tục bằng `--install`.

```bash
python3 scripts/PULP_FIR_RV32.py --root "$PWD" --check
```

Lệnh sau dùng GCC tương thích đầu tiên tìm thấy. Nếu cần, script tải [xPack 15.2.0-1](https://github.com/xpack-dev-tools/riscv-none-elf-gcc-xpack/releases/tag/v15.2.0-1) cho Linux x86-64, kiểm tra SHA-256 trước khi giải nén vào `~/tools/pulp-fir-xpack-15.2.0-1`, rồi build firmware. Có thể thêm `--archive /path/to/package.tar.gz` để dùng đúng gói xPack đã tải trước. Không cần sudo.

```bash
python3 scripts/PULP_FIR_RV32.py --root "$PWD" --install
```

Kiểm tra dòng `RV32_PROBE_OK` để biết compiler thực tế. Lần chạy tham chiếu dùng `riscv-none-elf-gcc` 15.2.0 với `-march=rv32imc_zicsr -mabi=ilp32`. Script chỉnh bản sao tạm của mã C và header, giữ nguyên nguồn trong `sw/`. Lệnh `make sw-all` gốc dùng tên compiler khác.

Khi thấy `FIR_FW_OK`, kiểm tra ba file sau trong `working_dir/fir-hwpe/sim/build/`. Nếu sửa firmware hoặc thấy thông báo `Stale`, chạy lại lệnh Python không cần `--install`.

```bash
ls -lh working_dir/fir-hwpe/sim/build/{tb_fir.rv32.elf,stim_instr.txt,stim_data.txt}
```

## 5. Chạy top và đọc kết quả

Bắt đầu với `WAVE=0` để hạn chế ghi đĩa. Mỗi lượt chạy ghi đè `run.log`. `WAVE=1` còn thay thế `wave.vcd` của testbench đó. Giữ riêng kết quả cũ nếu cần đối chiếu.

```bash
make -C working_dir/fir-hwpe verilator-run TESTBENCH=tb_fir_top WAVE=0 VERI_TIMEOUT=60s
tail -n 30 build/verilator/fir-hwpe/tb_fir_top/run.log
```

Để tái hiện lượt chạy có sóng, kiểm tra dung lượng đĩa trước. Tùy chọn `--run` của script Python cũng build lại firmware và chạy với `WAVE=1` cùng timeout 60 giây.

```bash
make -C working_dir/fir-hwpe verilator-run TESTBENCH=tb_fir_top WAVE=1 VERI_TIMEOUT=60s
```

Chỉ kết luận top PASS khi log có `errors=00000000` và Make in `FIR_PASS tb_fir_top`. Nếu gặp `exit=124`, kiểm tra reset, PC của CPU, giao dịch cấu hình FIR, IRQ, lệnh WFI và lần ghi mã trả về tại `0x80000000`. Log trống chưa đủ để kết luận CPU bị treo.

File sinh ra trong `build/`, `sim/build/`, cache IP và toolchain nằm ngoài nội dung cần commit.
