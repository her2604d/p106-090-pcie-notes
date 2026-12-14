#!/usr/bin/env python3
"""Pinned host<->device bandwidth for a CUDA GPU.

Usage: python3 bench_pcie.py [MiB] [runs] [device]
Prints median/max for H2D and D2H plus a VRAM write sanity check.
"""
import ctypes as C
import statistics
import sys
import time

MIB = 2 ** 20
SIZE_MB = int(sys.argv[1]) if len(sys.argv) > 1 else 256
RUNS = int(sys.argv[2]) if len(sys.argv) > 2 else 5
DEV = int(sys.argv[3]) if len(sys.argv) > 3 else 0

cuda = C.CDLL("libcuda.so.1")

def _err(rc):
    s = C.c_char_p()
    cuda.cuGetErrorString(rc, C.byref(s))
    return s.value.decode() if s.value else str(rc)

def proto(name, args, res=C.c_int):
    fn = getattr(cuda, name)
    fn.argtypes = args
    fn.restype = res
    return fn

cuInit = proto("cuInit", [C.c_uint])
cuDeviceGet = proto("cuDeviceGet", [C.POINTER(C.c_int), C.c_int])
cuCtxCreate = proto("cuCtxCreate_v2", [C.POINTER(C.c_void_p), C.c_uint, C.c_int])
cuMemAlloc = proto("cuMemAlloc_v2", [C.POINTER(C.c_void_p), C.c_size_t])
cuMemAllocHost = proto("cuMemAllocHost_v2", [C.POINTER(C.c_void_p), C.c_size_t])
cuMemsetD8 = proto("cuMemsetD8_v2", [C.c_void_p, C.c_ubyte, C.c_size_t])
cuMemcpyHtoD = proto("cuMemcpyHtoD_v2", [C.c_void_p, C.c_void_p, C.c_size_t])
cuMemcpyDtoH = proto("cuMemcpyDtoH_v2", [C.c_void_p, C.c_void_p, C.c_size_t])
cuCtxSynchronize = proto("cuCtxSynchronize", [])
cuMemFree = proto("cuMemFree_v2", [C.c_void_p])
cuMemFreeHost = proto("cuMemFreeHost", [C.c_void_p])
cuDeviceGetName = proto("cuDeviceGetName", [C.c_char_p, C.c_int, C.c_int])

def check(rc, what):
    if rc != 0:
        raise SystemExit(f"{what}: CUDA error {rc} ({_err(rc)})")

check(cuInit(0), "cuInit")
dev = C.c_int(); check(cuDeviceGet(C.byref(dev), DEV), "cuDeviceGet")
name = C.create_string_buffer(128); cuDeviceGetName(name, 128, dev)
ctx = C.c_void_p(); check(cuCtxCreate(C.byref(ctx), 0, dev), "cuCtxCreate")
print(f"GPU: {name.value.decode()}")

size = SIZE_MB * MIB
host = C.c_void_p(); check(cuMemAllocHost(C.byref(host), C.c_size_t(size)), "cuMemAllocHost")
C.memset(host, 0x5A, size)
buf = C.c_void_p(); check(cuMemAlloc(C.byref(buf), C.c_size_t(size)), "cuMemAlloc")

def timed(fn):
    t0 = time.perf_counter()
    rc = fn()
    cuCtxSynchronize()
    dt = time.perf_counter() - t0
    if rc != 0:
        raise SystemExit(f"copy failed: {rc} ({_err(rc)})")
    return size / dt / 1e9

# warmup
timed(lambda: cuMemcpyHtoD(buf, host, C.c_size_t(size)))
timed(lambda: cuMemcpyDtoH(host, buf, C.c_size_t(size)))

h2d = sorted(timed(lambda: cuMemcpyHtoD(buf, host, C.c_size_t(size))) for _ in range(RUNS))
d2h = sorted(timed(lambda: cuMemcpyDtoH(host, buf, C.c_size_t(size))) for _ in range(RUNS))
vram = timed(lambda: cuMemsetD8(buf, 0x33, C.c_size_t(size)))

print(f"buffer: {SIZE_MB} MiB pinned, runs: {RUNS}")
print(f"H2D : median {statistics.median(h2d):6.3f} GB/s   max {h2d[-1]:6.3f}   all {', '.join(f'{v:.3f}' for v in h2d)}")
print(f"D2H : median {statistics.median(d2h):6.3f} GB/s   max {d2h[-1]:6.3f}   all {', '.join(f'{v:.3f}' for v in d2h)}")
print(f"VRAM memset (sanity): {vram:7.1f} GB/s")

cuMemFree(buf); cuMemFreeHost(host)
