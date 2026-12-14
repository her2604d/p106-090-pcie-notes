# Scope and safety

These notes describe experiments on one P106L / P106-090 card. They are not a
general unlocking guide and come with no warranty.

- **VBIOS dump is read-only.** The procedure uses `nvflash --save`; it does not
  write to the card. Do not use these notes as flashing instructions.
- `nvflash` can brick a card if it is used to write a wrong or corrupted image.
  This repository does not cover writing.
- On Pascal, `nvflash` requires a driverless cold boot and allows only one
  flash-controller operation per boot. A failed attempt should be followed by a
  full power cycle, not a warm reboot.
- Secure Boot blocks unsigned kernel modules. `gen2kr.ko` or a patched
  `nvidia.ko` will not load without MOK enrollment or disabling Secure Boot.
- BAR0 access and runtime link retraining can take the card down. The safe
  window for register writes, if any, is probe-return; a reboot is the usual
  recovery.
- The 6 GB / 640 CUDA identification is specific to this sample. Other
  P106-090 cards may be the 3 GB / 768 CUDA variant.

Nothing here is affiliated with NVIDIA, TechPowerUp, or the projects linked in
the notes.
