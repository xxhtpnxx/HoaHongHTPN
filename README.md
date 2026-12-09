# CommissionTracker (v1.1.0) - iOS 16.5 Rootless

Goi project Theos hoan chinh de build tweak `.deb` chuan `THEOS_PACKAGE_SCHEME = rootless` cho iOS 16.5 (Dopamine).

## Cau truc thu muc
- `Makefile`: Cau hinh build rootless (`THEOS_PACKAGE_SCHEME = rootless`, `TARGET := iphone:clang:latest:15.0`).
- `control`: Thong tin goi `com.huynh.commissiontracker` (`iphoneos-arm64`).
- `Tweak.x`: Ma nguon giao dien Bang chot, Thong ke bieu do cot, tinh chia hoa hong %, tim kiem, sao luu/khoi phuc JSON va launcher (nut noi, cham 3 ngon tay, URL scheme `commissiontracker://open`).

## Cach build file .deb
Chay trong terminal Theos:
```bash
make clean && make package
```
File `.deb` se nam trong thu muc `packages/`. Cai bang Sileo hoac Zebra va Respring.
