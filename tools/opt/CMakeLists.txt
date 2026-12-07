# SPDX-FileCopyrightText: 2026 The llvm-seahorn Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception

set(LLVM_LINK_COMPONENTS
  AllTargetsAsmParsers
  AllTargetsCodeGens
  AllTargetsDescs
  AllTargetsInfos
  AggressiveInstCombine
  Analysis
  AsmParser
  BitWriter
  CFGuard
  CodeGen
  Core
  Coroutines
  IPO
  IRReader
  IRPrinter
  InstCombine
  Instrumentation
  MC
  ObjCARCOpts
  Plugins
  Remarks
  ScalarOpts
  Support
  Target
  TargetParser
  TransformUtils
  Vectorize
  Passes
  )

add_llvm_executable(seaopt
  AnalysisWrappers.cpp
  BreakpointPrinter.cpp
  GraphPrinters.cpp
  NewPMDriver.cpp
  PassPrinters.cpp
  PrintSCC.cpp
  opt.cpp

  # linking dynamic llvm library messes library include order


  DEPENDS
  intrinsics_gen
  SUPPORT_PLUGINS
  )
export_executable_symbols_for_plugins(seaopt)

# insert our libraries at the front
target_link_libraries(seaopt PRIVATE SeaLlvmIpo SeaInstCombine SeaLoops)
if (LLVM_LINK_LLVM_DYLIB)
  target_link_libraries(seaopt PRIVATE LLVM)
endif()

install(TARGETS seaopt RUNTIME DESTINATION bin)

if(LLVM_BUILD_EXAMPLES)
    target_link_libraries(seaopt PRIVATE ExampleIRTransforms)
endif(LLVM_BUILD_EXAMPLES)
