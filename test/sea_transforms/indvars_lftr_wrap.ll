; RUN: seaopt -S -sea-indvars < %s | %FileCheck %s

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"

declare void @use(i32)
declare void @use2(i32)

; Wrapping IV without flags: LFTR picks %j (starting at -5) over %i, so
; preserving ULT would exit immediately instead of wrapping. Must use NE.
; CHECK-LABEL: define void @wrap_ult(
; CHECK: icmp ne i32 %j.next,
define void @wrap_ult(i32 %n) {
entry:
  br label %loop

loop:
  %j = phi i32 [ -5, %entry ], [ %j.next, %loop ]
  %i = phi i32 [ 0, %entry ], [ %i.next, %loop ]
  call void @use(i32 %j)
  %j.next = add i32 %j, 1
  %i.next = add i32 %i, 1
  %cmp = icmp ult i32 %i.next, %n
  br i1 %cmp, label %loop, label %exit

exit:
  ret void
}

; Header-exit loop where %j.next has `nuw`, which SCEV copies onto %j's addrec
; even though %j wraps on the final unused latch increment when n == 5.
; CHECK-LABEL: define void @wrap_pre_nuw(
; CHECK: icmp ne i32 %j,
define void @wrap_pre_nuw(i32 %n) {
entry:
  br label %loop

loop:
  %j = phi i32 [ -5, %entry ], [ %j.next, %latch ]
  %i = phi i32 [ 0, %entry ], [ %i.next, %latch ]
  %cmp = icmp ult i32 %i, %n
  br i1 %cmp, label %latch, label %exit

latch:
  call void @use(i32 %j)
  %i.next = add nuw i32 %i, 1
  %j.next = add nuw i32 %j, 1
  br label %loop

exit:
  ret void
}

; Signed counterpart of @wrap_pre_nuw starting near INT_MAX.
; CHECK-LABEL: define void @wrap_pre_nsw(
; CHECK: icmp ne i32 %j,
define void @wrap_pre_nsw(i32 %n) {
entry:
  br label %loop

loop:
  %j = phi i32 [ 2147483643, %entry ], [ %j.next, %latch ]
  %i = phi i32 [ 0, %entry ], [ %i.next, %latch ]
  %cmp = icmp slt i32 %i, %n
  br i1 %cmp, label %latch, label %exit

latch:
  call void @use(i32 %j)
  %i.next = add nsw i32 %i, 1
  %j.next = add nsw i32 %j, 1
  br label %loop

exit:
  ret void
}

; Latch-exit loop where %k.next shares the SCEV node {-5,+,1} with %i, whose
; `add nuw` leaks <nuw> onto the shared node. Must still emit NE.
; CHECK-LABEL: define void @wrap_post_shared_scev(
; CHECK: icmp ne i32 %k.next,
define void @wrap_post_shared_scev(i32 %n) {
entry:
  br label %loop

loop:
  %k = phi i32 [ -6, %entry ], [ %k.next, %loop ]
  %i = phi i32 [ -5, %entry ], [ %i.next, %loop ]
  %c = phi i32 [ 0, %entry ], [ %c.next, %loop ]
  call void @use(i32 %k)
  call void @use2(i32 %i)
  %k.next = add i32 %k, 1
  %i.next = add nuw i32 %i, 1
  %c.next = add nuw i32 %c, 1
  %cmp = icmp ult i32 %c.next, %n
  br i1 %cmp, label %loop, label %exit

exit:
  ret void
}

; Nested loop where the inner IV start/limit are outer-loop AddRecs whose
; shared SCEV nodes inherit nsw from twin increments. Because LFTR switches
; from %i to %j, the purely structural guard falls back to NE.
; CHECK-LABEL: define void @wrap_nested_addrec(
; CHECK: icmp ne i32 %j,
define void @wrap_nested_addrec() {
entry:
  br label %outer

outer:
  %c = phi i32 [ 0, %entry ], [ %c.next, %olatch ]
  %v = phi i32 [ 2147483644, %entry ], [ %v.next, %olatch ]
  %w = phi i32 [ 2147483644, %entry ], [ %w.next, %olatch ]
  %y = phi i32 [ 2147483646, %entry ], [ %y.next, %olatch ]
  %z = phi i32 [ 2147483646, %entry ], [ %z.next, %olatch ]
  call void @use2(i32 %y)
  br label %loop

loop:
  %j = phi i32 [ %v, %outer ], [ %j.next, %latch ]
  %i = phi i32 [ -1, %outer ], [ %i.next, %latch ]
  %cmp = icmp slt i32 %i, 1
  br i1 %cmp, label %latch, label %olatch

latch:
  call void @use(i32 %j)
  %t = add i32 %w, %j
  call void @use2(i32 %t)
  %t2 = add i32 %z, %j
  call void @use2(i32 %t2)
  %j.next = add i32 %j, 1
  %i.next = add i32 %i, 1
  br label %loop

olatch:
  %v.next = add i32 %v, 1
  %w.next = add nsw i32 %w, 1
  %z.next = add nsw i32 %z, 1
  %y.next = add i32 %y, 1
  %c.next = add i32 %c, 1
  %oc = icmp ne i32 %c.next, 3
  br i1 %oc, label %outer, label %exit

exit:
  ret void
}

; Nested loop where an outer-loop AddRec with a leaked nsw twin feeds the inner
; IV start through a merge phi (hiding the AddRec inside a SCEVUnknown).
; Because LFTR switched from %i to %j, the purely structural guard emits NE.
; CHECK-LABEL: define void @wrap_nested_phi(
; CHECK: icmp ne i32 %j,
define void @wrap_nested_phi(i1 %b) {
entry:
  br label %outer

outer:
  %c = phi i32 [ 0, %entry ], [ %c.next, %olatch ]
  %v = phi i32 [ -2147483647, %entry ], [ %v.next, %olatch ]
  %w = phi i32 [ -2147483647, %entry ], [ %w.next, %olatch ]
  br i1 %b, label %pa, label %pb

pa:
  br label %m

pb:
  br label %m

m:
  %s = phi i32 [ %v, %pa ], [ -2147483648, %pb ]
  br label %loop

loop:
  %j = phi i32 [ %s, %m ], [ %j.next, %latch ]
  %i = phi i32 [ -1, %m ], [ %i.next, %latch ]
  %cmp = icmp slt i32 %i, 1
  br i1 %cmp, label %latch, label %olatch

latch:
  call void @use(i32 %j)
  %t = add i32 %w, %j
  call void @use2(i32 %t)
  %j.next = add i32 %j, 1
  %i.next = add i32 %i, 1
  br label %loop

olatch:
  %v.next = add i32 %v, -1
  %w.next = add nsw i32 %w, -1
  %c.next = add i32 %c, 1
  %oc = icmp ne i32 %c.next, 3
  br i1 %oc, label %outer, label %exit

exit:
  ret void
}

; Positive case: rotated loop with symbolic start `a` and bound `b` keeps SLT
; because LFTR keeps the same IV and post-inc compare position.
; CHECK-LABEL: define void @keep_slt_symbolic_start(
; CHECK: icmp slt i32 %i.next, %b
define void @keep_slt_symbolic_start(i32 %a, i32 %b) {
entry:
  %guard = icmp slt i32 %a, %b
  br i1 %guard, label %loop, label %exit

loop:
  %i = phi i32 [ %a, %entry ], [ %i.next, %loop ]
  call void @use(i32 %i)
  %i.next = add i32 %i, 1
  %cmp = icmp slt i32 %i.next, %b
  br i1 %cmp, label %loop, label %exit

exit:
  ret void
}

; Positive case: header-exit unsigned loop keeps the same IV and pre-inc
; compare position, so Case 1 preserves ULT.
; CHECK-LABEL: define void @keep_ult_header(
; CHECK: icmp ult i32 %i, %n
define void @keep_ult_header(i32 %n) {
entry:
  br label %loop

loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %latch ]
  %cmp = icmp ult i32 %i, %n
  br i1 %cmp, label %latch, label %exit

latch:
  call void @use(i32 %i)
  %i.next = add i32 %i, 1
  br label %loop

exit:
  ret void
}

; Positive case: rotated signed loop keeps the same IV and post-inc compare
; position, so Case 1 preserves SLT.
; CHECK-LABEL: define void @keep_slt_rotated(
; CHECK: icmp slt i32 %i.next, %n
define void @keep_slt_rotated(i32 %n) {
entry:
  %guard = icmp sgt i32 %n, 0
  br i1 %guard, label %loop, label %exit

loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %loop ]
  call void @use(i32 %i)
  %i.next = add nsw i32 %i, 1
  %cmp = icmp slt i32 %i.next, %n
  br i1 %cmp, label %loop, label %exit

exit:
  ret void
}

; Positive case: widened 64-bit pointer-indexing loop still preserves SLT after
; width reconciliation.
; CHECK-LABEL: define void @keep_slt_widened(
; CHECK: icmp slt i64 %sea-indvars.iv.next, %wide.trip.count
define void @keep_slt_widened(i32 %n, ptr %p) {
entry:
  %guard = icmp sgt i32 %n, 0
  br i1 %guard, label %loop, label %exit

loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %loop ]
  %idx = zext nneg i32 %i to i64
  %gep = getelementptr inbounds i32, ptr %p, i64 %idx
  store i32 %i, ptr %gep, align 4
  %i.next = add nuw nsw i32 %i, 1
  %cmp = icmp slt i32 %i.next, %n
  br i1 %cmp, label %loop, label %exit

exit:
  ret void
}
