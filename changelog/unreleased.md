# Unreleased

## Binary parsing on x86-64

The JIT can keep the cursor in registers across guarded byte loops. In
12 rounds the sequential decimal parser took 9.279 ms, compared with
30.590 ms on v0.2.0 and 18.622 ms on OTP 29.1.2 JIT. See the
[scope, measurements and checks](../docs/byte-fold.md).

## Follow-up for 0.3.0

Investigate the [6.8% ping-pong regression](0.2.0.md#paired-messaging-retest) and repeat the shallow-mailbox measurements.
