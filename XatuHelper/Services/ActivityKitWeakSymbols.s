#if __arm64__
// Force N_WEAK_REF on ActivityKit.ActivityStyle symbols (introduced in iOS 18.0)
// so dyld4 on iOS 17.x does not abort at launch when resolving strong symbol references
// inside `if #available(iOS 26, *)` blocks.
.weak_reference _$s11ActivityKit0A5StyleO8standardyA2CmFWC
.weak_reference _$s11ActivityKit0A5StyleOMa
.weak_reference _$s11ActivityKit0A5StyleOMn
#endif
