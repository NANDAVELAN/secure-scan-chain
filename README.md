# Secure Scan Chain: Blocking Read and Write Attacks on a RISC-V-Coupled AES Coprocessor

Scan chains let chip testers read and write almost every flip-flop in a design. An attacker can use the same access to read out an AES key, or to write in a key and plaintext of their choosing. This project attaches an AES-128 coprocessor to a PicoRV32 RISC-V core, demonstrates both kinds of attack on it, and adds a **scan lock** that blocks them, tested in simulation and shown on a Spartan-7 FPGA.

The work is published in two accepted papers (see [Papers](#papers)).

## The problem in one table

The AES datapath has a 645-bit scan chain holding the key, round key, state, plaintext and control bits. Measured while the device is locked ([`tb_attack_defenses.v`](sim/tb_attack_defenses.v)):

| Attack through the scan chain | No lock | Read masking only | **Write-blocking lock** | Unlocked (control) |
|---|---|---|---|---|
| Read out the AES key | succeeds | **blocked** | **blocked** | succeeds |
| Spoof the ciphertext | succeeds | succeeds | **blocked** | succeeds |
| Inject a key and plaintext, then use the chip as an encryption oracle | succeeds | succeeds | **blocked** | succeeds |
| Wipe the key register | succeeds | succeeds | **blocked** | succeeds |

Hiding `scan_out` while locked (read masking) looks secure, because the key no longer comes out. But `scan_in` stays open, so an attacker can still write: 388 of the 645 bits remain writable. The write-blocking lock also freezes every scan cell while locked, which closes all four attacks. Once unlocked, the chain works normally for testing.

## How it works

```mermaid
flowchart LR
    CPU[PicoRV32<br/>RISC-V core] -- PCPI custom instruction --> AES[AES-128 coprocessor<br/>645-bit scan chain]
    T[Tester or attacker] -- scan_en, scan_in --> G{Scan lock}
    G -- unlocked: shift normally --> AES
    G -. locked: chain frozen, scan_out forced to 0 .-> AES
    AES -- scan_out --> G --> T
    C[32-bit unlock code] --> L[Lock controller<br/>starts locked, 3 tries, then lockout]
    L -- locked --> G
```

- **Scan cells.** Every datapath register in the coprocessor is built from [`scan_cell.v`](rtl/scan_cell.v) and [`scan_chain.v`](rtl/scan_chain.v), so attacks are measured on the real chain rather than assumed.
- **Defences.** [`aes_core_def.v`](rtl/aes_core_def.v) and [`aes_pcpi_def.v`](rtl/aes_pcpi_def.v) hold the defence variants, selected with the `DEFENSE_LEVEL` parameter. Level 1 is read masking; level 4 is the write-blocking lock.
- **Lock controller.** [`scan_lock_controller_v2.v`](rtl/scan_lock_controller_v2.v) powers up locked and needs a 32-bit code to open. Three wrong codes start a lockout, so guessing is slow.
- **No functional cost.** Encryption matches the FIPS-197 test vector with the lock on or off, including when firmware on the RISC-V core drives it.

## Results

| | Read-masking lock | Write-blocking lock with hardened controller |
|---|---|---|
| Added logic | 14 LUTs, 1 flip-flop | 58 LUTs (2.05%), 35 flip-flops (2.86%) |
| Target | Spartan-7 XC7S50 | Spartan-7 XC7S50, meets 100 MHz |

Percentages are relative to the unprotected design. Figures are from the Vivado implementation reported in the papers.

## Run the simulations

The testbenches check themselves and run with either simulator:

```bash
scripts/run_regression.sh                  # Icarus Verilog
SIM=xsim scripts/run_regression.sh         # Vivado's simulator, with Vivado's bin folder on PATH
scripts/run_regression.sh tb_attack_defenses tb_scan_lock   # just some of them
```

Good starting points:

| Testbench | Shows |
|---|---|
| [`tb_scan_attack.v`](sim/tb_scan_attack.v) | Recovering the full AES key through `scan_out` |
| [`tb_attack_write_inject.v`](sim/tb_attack_write_inject.v) | Writing a chosen key and plaintext through `scan_in` |
| [`tb_attack_defenses.v`](sim/tb_attack_defenses.v) | Every attack against every design, the table above |
| [`tb_attack_bruteforce.v`](sim/tb_attack_bruteforce.v), [`tb_lock_v2.v`](sim/tb_lock_v2.v) | Guessing the unlock code, before and after the lockout was added |
| [`tb_cpu_driven_aes.v`](sim/tb_cpu_driven_aes.v) | Encryption driven by firmware on the RISC-V core |

[`scripts/mutate.py`](scripts/mutate.py) breaks the defences on purpose (12 deliberate bugs) and checks that the testbenches catch each one.

## Try it on the board

The demo runs on a Real Digital Boolean Board (Spartan-7 XC7S50). Two copies of the coprocessor share one bitstream: one with read masking only, one with the write-blocking lock. Switch `sw[0]` picks which one is active.

```bash
vivado -mode batch -source scripts/create_project.tcl                    # write-blocking demo
vivado -mode batch -source scripts/create_project.tcl -tclargs board_top # read-lock demo with 7-segment display
```

Connect a serial terminal at 115200 8N1 and play the attacker:

| Command | Does |
|---|---|
| `S` | Show status: locked, locked out |
| `U` + 8 hex digits | Try an unlock code |
| `L` | Lock again |
| `K` + 32 hex digits | Load an AES key |
| `B` + 32 hex digits | Load a plaintext block |
| `E` | Encrypt and print the ciphertext |
| `R` | Scan-read all 645 bits |
| `W` + 32 hex digits | Scan-write 128 bits |

Try `K`, `B`, `E`, lock it, then `W` and `E` again: with read masking only, the ciphertext changes; with the write-blocking lock it doesn't.

## Repository layout

| Folder | Contents |
|---|---|
| [`rtl/`](rtl) | AES coprocessor, scan chain, lock, defence variants and board support. `picorv32.v` is the RISC-V core. |
| [`sim/`](sim) | Testbenches, including one per attack |
| [`constraints/`](constraints) | Boolean Board pin constraints for both demos |
| [`scripts/`](scripts) | Test runner, mutation testing and Vivado project setup |

## Limitations

- The unlock code is a constant in the bitstream, not set per device.
- The whole chain is frozen while locked, so the chip can't be tested until it is unlocked.
- Results come from simulation and one board; the lock has not been formally verified.

## Papers

**Beyond Output Masking: Blocking Scan-Based Read and Write Attacks on a RISC-V-Coupled AES Coprocessor**
Madhavan R, Nandavelan SPS, R. Umamaheswari. Accepted at IDCIoT 2027.

<details>
<summary>Abstract</summary>

Scan chains provide serial access to almost every flip-flop of a chip, and the same access allows an adversary to read secrets and to write chosen values. Output masking, a widely used response protection, blocks scan_out while the device is locked but can leave scan_in writable. This paper examines whether output masking alone protects a processor-coupled AES-128 coprocessor against an attacker who can still write through scan_in while the device is locked. On the shared 645-bit scan chain, output masking leaves 0 bits observable but 388 bits writable. One scan-read attack and three scan-write attacks were evaluated: the read is blocked, whereas key and plaintext injection, ciphertext spoofing and key wiping all succeed without unlocking the chip. A write-blocking scan lock that freezes the entire chain and masks scan_out while locked is proposed and compared with the undefended design and four weaker design variants. In RTL simulation cross-checked against an independent AES implementation, write blocking stops all demonstrated locked-state attacks, encryption remains bit-exact with the NIST known-answer test, and the chain remains fully testable when unlocked. Vivado implementation on the Spartan-7 XC7S50CSGA324-1 shows that the write-blocking lock with a hardened unlock controller adds 58 LUTs and 35 flip-flops (2.05% and 2.86% of the baseline) and meets a 100 MHz constraint. A Boolean Board demonstration reproduces the contrast in hardware: the same injection succeeds against output masking and is blocked by write blocking.

</details>

**Selective Scan-Chain Locking for a Processor-Coupled AES-128 Coprocessor**
Umamaheswari Ramalingam, Durgadevi A, Madhavan R, Nandavelan SPS. Accepted at ICMSS 2026 (5th International Conference on Communication, Microelectronics, Signal Processing and Systems).

<details>
<summary>Abstract</summary>

Scan chains are an essential design-for-test feature that provides access to nearly all flip-flops inside a chip, yet they are also a well-known side channel: by halting computation while a cryptographic key resides in a scannable register, an attacker with scan access can shift the register contents out directly. This paper designs, implements, and verifies a RISC-V system-on-chip composed of an unmodified PicoRV32 core and a custom AES-128 coprocessor connected through the Pico Co-Processor Interface (PCPI). Every scan-relevant register in the coprocessor is explicitly modeled as a scannable primitive, so that vulnerability to a scan-based key-recovery attack is measured directly rather than inferred. The baseline vulnerability is demonstrated by recovering the complete AES-128 master key through the coprocessor's scan port without any hierarchical or debug access. A segmented, masking-based scan lock is then designed that isolates only the key-bearing registers, 256 of the coprocessor's 645 scan bits, behind a fail-safe, access-controlled gate. When locked, the segment output is forced combinationally to a constant value regardless of shift count, as verified at ten boundary shift counts ranging from zero to more than twice the chain length. When unlocked, scan behavior is identical to the undefended baseline. The defense incurs no functional cost: the encryption path produces bit-exact known-answer-test ciphertext regardless of lock state, including when driven by firmware executing on the processor core itself. The design is verified through a 12-testbench regression suite, spanning the primitive scan cell through a full processor-driven run, and is implemented and validated on a Xilinx Spartan-7 FPGA, where the lock hardware costs only 14 LUTs and one flip-flop.

</details>

DOI links will be added once the proceedings are published.

## Team

- **Madhavan R**
- **Nandavelan S P S**

Final-year project, Department of Electronics and Communication Engineering, Saveetha Engineering College, Chennai.

## Credits

[`picorv32.v`](rtl/picorv32.v) is the [PicoRV32](https://github.com/YosysHQ/picorv32) core by Claire Xenia Wolf, under the ISC licence (notice kept in the file).
