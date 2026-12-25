#!/usr/bin/env python3
"""User-local GCC for the PULP_LAB standalone FIR exercise. Standard Python 3 only."""
import argparse, hashlib, os, platform, shutil, struct, subprocess, sys, tempfile, urllib.request
from pathlib import Path

HOME = Path.home()
TOOLS = HOME/'tools'
DEST = TOOLS/'pulp-fir-xpack-15.2.0-1'
ARCHIVE = 'xpack-riscv-none-elf-gcc-15.2.0-1-linux-x64.tar.gz'
URL = 'https://github.com/xpack-dev-tools/riscv-none-elf-gcc-xpack/releases/download/v15.2.0-1/' + ARCHIVE
SHA = 'aaaa8060c914851a3e5ee1ba82cc3d6f80972f90638a05c6e823a37557a33758'
NAMES = ('riscv32-unknown-elf-gcc','riscv-none-elf-gcc','riscv64-unknown-elf-gcc')

def need(cond, why):
    if not cond: raise SystemExit('STOP ' + why)

def install(archive):
    need(platform.system()=='Linux' and platform.machine()=='x86_64','xPack requires Linux x86_64')
    need(not DEST.exists(), 'Inspect existing installation: '+str(DEST))
    TOOLS.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=TOOLS) as temp:
        temp=Path(temp)
        if not archive:
            archive=HOME/'Downloads'/ARCHIVE
        if not archive.is_file():
            need(archive==HOME/'Downloads'/ARCHIVE, 'Missing archive '+str(archive))
            print('Downloading',URL,flush=True)
            archive=temp/ARCHIVE
            with urllib.request.urlopen(URL,timeout=90) as src, archive.open('xb') as dst:
                shutil.copyfileobj(src,dst,1024*1024)
        print('Checking SHA256',archive,flush=True)
        h=hashlib.sha256()
        with archive.open('rb') as f:
            for block in iter(lambda:f.read(1024*1024),b''): h.update(block)
        need(h.hexdigest()==SHA,'Archive checksum mismatch. Nothing extracted.')
        root=temp/'unpack'
        root.mkdir()
        subprocess.run(['tar','-xzf',str(archive),'-C',str(root),'--no-same-owner'],check=True)
        matches=list(root.glob('*/bin/riscv-none-elf-gcc'))
        need(len(matches)==1,'Unexpected xPack archive structure')
        matches[0].parent.parent.rename(DEST)
        print('Installed',DEST)
    return DEST/'bin'/NAMES[1]

def elf32(raw):
    need(raw[:6]==b'\x7fELF\x01\x01' and struct.unpack_from('<H',raw,18)[0]==243,'Expected RV32 little-endian ELF')

def probe(cc,tmp):
    for arch in ['rv32imc_zicsr','rv32imc']:
        opts=['-march='+arch,'-mabi=ilp32','-ffreestanding','-msmall-data-limit=0']
        r=subprocess.run([str(cc),*opts,'-x','c','-c','-','-o',str(tmp/'probe.o')],
            input='#include <stdint.h>\nuint32_t f(void){asm volatile("csrr a0, 0xf14");return 0;}\n',
            text=True,capture_output=True)
        if r.returncode==0:
            elf32((tmp/'probe.o').read_bytes())
            print('RV32_PROBE_OK',cc,*opts)
            subprocess.run([str(cc),'--version'],check=True)
            return opts
    print('Probe failed:',cc,r.stderr[:500])

def prepare(sw,tmp):
    c=(sw/'tb_fir.c').read_text()
    old='#include "hal_fir.h"\n#include "tinyprintf.h"'
    need(old in c,'Review tb_fir.c include order')
    (tmp/'tb_fir.c').write_text(c.replace(old,'#include "tinyprintf.h"\n#include "hal_fir.h"'))
    tiny=(sw/'tinyprintf.h').read_text()
    (tmp/'tinyprintf.h').write_text(tiny.replace('void putf(char *null, char c)','void putf(void *null, char c)'))
    hal=(sw/'hal_fir.h').read_text()
    (tmp/'hal_fir.h').write_text(hal.replace('*(int *)(FIR_ADDR_BASE','*(volatile int *)(FIR_ADDR_BASE'))

def images(raw):
    # Match sw/stim_utils.py PT_LOAD layout and sw/stim_split.py low 24-bit mapping.
    elf32(raw)
    need(struct.unpack_from('<H',raw,16)[0]==2,'ELF is not executable')
    off=struct.unpack_from('<I',raw,28)[0]
    size,count=struct.unpack_from('<HH',raw,42)
    im=bytearray(32768*4)
    dm=bytearray(262144*4)
    for i in range(count):
        typ,pos,vaddr,addr,n,mem,flags,align=struct.unpack_from('<8I',raw,off+i*size)
        if typ!=1 or not n: continue
        need(n<=mem and pos+n<=len(raw),'Invalid ELF segment')
        a=addr & 0xffffff
        need(addr>>24==0x1c,'Unexpected physical address '+hex(addr))
        if a+n<=0x8000: buf=im
        elif a>=0x10000 and a+n<=0x1e000: buf=dm
        else: raise SystemExit('Unexpected firmware segment '+hex(addr))
        buf[a:a+n]=raw[pos:pos+n]
    need(im[0x80]&127==0x6f and any(dm),'Missing boot JAL or initialized data')
    def dump(b): return '\n'.join('%08x'%v for v, in struct.iter_unpack('<I',b))
    return dump(im)+'\n',dump(dm)

def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--root',type=Path,default=HOME/'Documents/PULP_LAB')
    ap.add_argument('--install',action='store_true',help='Install pinned xPack locally only if no working RV32 compiler')
    ap.add_argument('--archive',type=Path,help='Local verified xPack tar.gz for --install')
    ap.add_argument('--run',action='store_true',help='Run existing Verilator target after firmware build')
    ap.add_argument('--check',action='store_true',help='Only probe existing compilers')
    a=ap.parse_args()
    fir=a.root.resolve()/'working_dir/fir-hwpe'
    sw=fir/'sw'
    need((sw/'tb_fir.c').is_file() and (fir/'verilator.mk').is_file(),'Check --root and FIR Makefiles')
    if (HOME/'Documents/PULP_LAB-cloud-monorepo/.bender').is_dir():
        os.environ.setdefault('BENDER_DB_DIR',str(HOME/'Documents/PULP_LAB-cloud-monorepo/.bender'))
    for tool in ('git','bender','verilator','make','g++','timeout'):
        print(tool,shutil.which(tool) or 'NOT FOUND',flush=True)
    with tempfile.TemporaryDirectory() as temp:
        tmp=Path(temp)
        paths=[Path(shutil.which(n)) for n in NAMES if shutil.which(n)]
        paths+=[DEST/'bin'/NAMES[1]]
        for name in NAMES:
            paths.extend(TOOLS.glob('*/bin/'+name))
        opts=None
        for cc in dict.fromkeys(paths):
            if cc.is_file() and os.access(cc,os.X_OK):
                try: opts=probe(cc,tmp)
                except OSError as err: print(err)
                if opts: break
        if a.check:
            need(opts,'No usable RV32 compiler found. Use --install.')
            return
        if not opts and a.install:
            cc=install(a.archive)
            opts=probe(cc,tmp)
        need(opts,'No usable RV32 compiler. Use --install.')
        prepare(sw,tmp)
        exe=tmp/'tb_fir'
        cmd=[str(cc),*opts,'-std=gnu11','-O1','-fno-builtin','-DTINYPRINTF_DEFINE_TFP_SPRINTF=0',
             '-I'+str(sw),str(sw/'crt0.S'),str(tmp/'tb_fir.c'),'-nostdlib','-nostartfiles',
             '-Wl,--no-relax,-e,_start','-T'+str(sw/'link.ld'),'-o',str(exe)]
        print('Building',*cmd,flush=True)
        subprocess.run(cmd,cwd=fir,check=True)
        ins,data=images(exe.read_bytes())
        out=fir/'sim/build'
        need(out.resolve()==out,'Refusing redirected sim/build')
        out.mkdir(parents=True,exist_ok=True)
        with tempfile.TemporaryDirectory(dir=out) as st:
            for name,payload in [('tb_fir.rv32.elf',exe.read_bytes()),('stim_instr.txt',ins.encode()),('stim_data.txt',data.encode())]:
                p=Path(st)/name
                p.write_bytes(payload)
                p.replace(out/name)
                print('Created',out/name,len(payload),'bytes')
        print('FIR_FW_OK',flush=True)
    if a.run:
        for tool in ('make','git','bender','verilator','g++','timeout'):
            need(shutil.which(tool),'Missing '+tool+'. Activate OSS CAD Suite and pulp-lab-env.sh.')
        subprocess.run(['make','verilator-run','TESTBENCH=tb_fir_top','WAVE=1','VERI_TIMEOUT=60s'],cwd=fir,check=True)

if __name__=='__main__':
    try: main()
    except (OSError,subprocess.CalledProcessError,struct.error) as e:
        sys.exit('STOP '+str(e))
