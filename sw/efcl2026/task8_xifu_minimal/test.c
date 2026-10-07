/*
 * Copyright (C) 2018 ETH Zurich and University of Bologna
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include <stdio.h>
#include <stdint.h>


int main()
{
  /*
    Mỗi biến 32-bit chứa hai phần tử signed 16-bit.
    x[15:0]  = 5
    x[31:16] = 2
    y[15:0]  = 6
    y[31:16] = 3
  */
  uint32_t x = (2u << 16) | 5u;
  uint32_t y = (3u << 16) | 6u;
  uint32_t z = 0;

  /* 
    Dot-product mong đợi:
    expected  = 5 * 6 + 2 * 3
              = 30 + 6
              = 36
  */
  uint32_t expected = 36;

  /* 
    CV32E40X là kiến trúc 32-bit.
    uintptr_t là kiểu chuẩn để chứa địa chỉ.
  */
  uint32_t px = (uint32_t)&x;
  uint32_t py = (uint32_t)&y;
  uint32_t pz = (uint32_t)&z;
  
  // inline assembly
  //asm volatile("add <RISC-V reg>, zero, %0" ::"r"(<C pointer>));
  asm volatile("add t0, zero, %0" ::"r"(px));
  asm volatile("add t1, zero, %0" ::"r"(py));
  asm volatile("add t2, zero, %0" ::"r"(pz));
  

  // xfirlw   xr1, 0(t0)
  // xfirlw   xr2, 0(t1)
  // xfirdotp xr3, xr1, xr2
  // xfirsw   0(t2), xr3

  // xfirlw   xr1, 0(t0)     -  (000000000000__00101__000__00001__10_110_11) - 0x000280DB
  asm volatile(".word 0x000280DB");
  //asm volatile("xor zero, zero, zero");
  // xfirlw   xr2, 0(t1)     -  (000000000000__00110__000__00010__10_110_11) - 0x0003015B
  asm volatile(".word 0x0003015B");
  //asm volatile("xor zero, zero, zero");
  // xfirdotp xr3, xr1, xr2  -  (0000000__00010__00001__010__00011__10_110_11) - 0x0020A1DB
  asm volatile(".word 0x0020A1DB");
  //asm volatile("xor zero, zero, zero");
  // xfirsw   0(t2), xr3     -  (0000000__00011__00111__001__00000__10_110_11) - 0x0033905B
  asm volatile(".word 0x0033905B");
  //asm volatile("xor zero, zero, zero");
  //printf("Hello !\n");
  
  return z == expected ? 0 : 1;
}
