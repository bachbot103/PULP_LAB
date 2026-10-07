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

/* 
 * Mantainer: Luca Valente, luca.valente2@unibo.it
 */
#include <stdio.h>
#include <stdint.h>
#include "common.h"
#include "fir.h"

void fir16(
  const int16_t *arr,
  const int16_t *coeff,
  //int16_t       *output,
  int16_t       *output0,
  int16_t       *output1,
  unsigned      arr_len,
  unsigned      coeff_len,
  unsigned      right_shift
) {
  //for (int i=0; i < arr_len; i++) {
  //  int32_t sum=0;
//
  //  for (int j=0; j < coeff_len; j++) {
  //    sum += (int32_t)arr[i + j] * (int32_t)coeff[j];
  //    // 50 16_bit additions so need accumulator sum width long enough, in this case int32_t 
  //    // Accumulate 50 signed 16-bit products.
  //    // Each 16x16 multiplication produces a 32-bit result.
  //    // int32_t is sufficient for the normalized coefficients and test data used here.
  //    // TASK do something useful here!
  //  }
//
  //  // shift accumulator and fit it into 16 bits
  //  // Q15 x Q15 produces a product with 30 fractional bits.
  //  // Accumulation preserves the same 30-bit fractional scaling,
  //  // although additional integer bits may be required for the sum.
  //  // Shift right by 15 to convert the result back to Q15,
  //  // then store it as a signed 16-bit value.
  //  output[i] = (int16_t)(sum >> right_shift);
  //}

  for (int i=0; i<arr_len; i+=2) {
    int32_t sum0=0, sum1=0;
    for (int j=0; j<coeff_len; j++) {
      sum0 += arr[i+0+j] * coeff[j];
      sum1 += arr[i+1+j] * coeff[j];
    }
    // shift accumulator and fit it into 16 bits
    output0[i] = (int16_t)(sum0 >> right_shift);
    output1[i] = (int16_t)(sum1 >> right_shift);
 }
}

