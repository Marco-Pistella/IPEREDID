# **IPEREDID 1.2.1**  
**Synthetic EDID provider TSR for DOS**

IPEREDID is a DOS TSR that allows **synthetic EDID data** to be supplied to the system, independently of the physically connected monitor.  
It was originally developed as a support tool for **X‑VESA**, enabling EDID testing even on hardware where VESA function **4F15h** is missing, incomplete, or supports fewer DDC controllers than required.

IPEREDID intercepts VESA EDID requests and can return user‑provided 128‑byte EDID blocks for up to **8 independent DDC controllers**.

---

## **Features**

- Memory‑resident TSR with **INT 10h hooking** and a minimal footprint: 240 bytes, plus 144 bytes for each loaded EDID  
- Support for **8 DDC controllers** (0–7), each with its own EDID file  
- Selective interception of **VESA function 4F15h**  
- Three per‑controller flags:
  - **Disable BIOS** — reports the controller as not supported; the physical BIOS is not called  
  - **Disable Monitor** — reports “no monitor present”  
  - **Override** — returns the user‑loaded EDID block  
- EDID loading from binary files (exactly 128 bytes)  
- Tabular status display (`/S`)  
- Safe uninstallation (`/U`), which frees all the memory  
- DOS exit codes (`ERRORLEVEL`) for use in batch files  
- Fully compatible with X‑VESA and any DOS software using VESA 4F15h  

---

## **Why IPEREDID exists**

Some systems:

- do not implement VESA 4F15h  
- return invalid EDID data  
- expose fewer DDC controllers than required  
- behave inconsistently with multiple monitors  

IPEREDID solves this by **intercepting 4F15h** and returning known, user‑supplied EDID blocks.  
This makes it possible to test EDID parsing logic (e.g., in X‑VESA) without relying on the physical monitor.

---

## **Installation**

```
IPEREDID.COM
```

If already installed, IPEREDID refuses to reinstall.

Once resident, it intercepts all INT 10h calls and handles 4F15h according to its configuration.

---

## **Loading an EDID file**

```
IPEREDID.COM <controller> <file>
```

- `<controller>` = DDC controller number (0–7)  
- `<file>` = 128‑byte EDID binary file  

Examples:

```
IPEREDID.COM 0 MONITOR.BIN
IPEREDID.COM 3 C:\EDID\SAMSUNG.BIN
```

Loading a file automatically enables **Override** for that controller and makes the EDID available (**Load** = YES).  
Each EDID is stored in its own DOS memory block (128 bytes + 16 bytes MCB), allocated the first time a file is loaded on that controller and freed by `/U`.

---

## **Per‑controller flags**

```
IPEREDID.COM <controller> /A   Toggle Disable BIOS
IPEREDID.COM <controller> /B   Toggle Disable Monitor
IPEREDID.COM <controller> /C   Toggle Override
```

- **/A – Disable BIOS**  
  Answers as a BIOS without function 4F15h (`AX` returned unchanged, “not supported”); the physical BIOS is not called.

- **/B – Disable Monitor**  
  Forces return code 14Fh (“no monitor present”).

- **/C – Override**  
  Returns the loaded EDID block (only if a file is present).

---

## **Status display**

```
IPEREDID.COM /S
```

Shows a table with:

- Load (YES/NO)  
- Override  
- Disable BIOS  
- Disable Monitor  

---

## **Uninstallation**

```
IPEREDID.COM /U
```

Uninstalls only if IPEREDID is the **last TSR** that hooked INT 10h.

---

## **Technical details**

### **INT 10h hooking**
IPEREDID replaces the INT 10h vector and chains to the previous handler when needed.

### **4F15h interception logic**
Based on the controller number in **CX**:

- **BL=00h** → capability check: returns `AX=004Fh`, `BX=0103h` (1 second per block, DDC1 + DDC2)  
- **BL=01h** → EDID read logic with full flag handling (only block 0 exists: `DX<>0` returns `AX=014Fh`)  
- **BL>01h or CX>=8** → forwarded to BIOS  

### **EDID format**
- Must be **exactly 128 bytes**  
- No checksum or header validation is performed  

### **TSR communication**
IPEREDID uses proprietary INT 10h codes to:

- detect an already‑resident instance  
- access internal data structures  

---

## **System requirements**

- MS‑DOS 5.0 or later  
- 80386 CPU or better  
- Application using VESA 4F15h (e.g., X‑VESA)  
- 240 bytes of conventional memory (+144 bytes for each loaded EDID)  

---

## **License**

Released under the **MIT License**.  
See the `LICENSE` file for details.

---

## **Latest version**

IPEREDID is distributed together with X‑VESA.  
The latest versions can be found at:

- IPEREDID: https://github.com/Marco-Pistella/IPEREDID  
- X‑VESA: https://github.com/Marco-Pistella/X-VESA  

---

## **Author**

**Marco Pistella**  
mpistella@libero.it

Bug reports and suggestions are welcome.

---

## **Notes**

IPEREDID was designed as a companion tool for X‑VESA, but it is useful for any DOS application that queries EDID data via VESA 4F15h.  
Configuration can be changed at any time while the TSR is resident.

---
