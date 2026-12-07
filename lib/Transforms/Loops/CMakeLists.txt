# SPDX-FileCopyrightText: 2026 The llvm-seahorn Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception

add_llvm_library(SeaLoops
  IndVarSimplify.cc
  FakeLatchExit.cc
  SeaSCEVUtils.cc
  LoopRotation.cc
  LoopUnrollPass.cc
)
