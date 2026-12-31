#!/usr/bin/env python3
"""Assemble Microsoft's 6502 BASIC 1.1 source (MACRO-10 syntax) to a binary.

usage: asm.py SOURCE.asm OUT.bin [SYMBOLS.txt]

Microsoft's m6502.asm was written for the PDP-10's MACRO-10 assembler and a
6502 opcode file that was not published with it. This is just enough of both to
assemble that one source: conditionals, macros, radix changes, and the opcode
names it uses (LDAI immediate, LDADY indirect-Y, JMPD indirect).
"""
import re
import sys

OPS = {  # imm zp zpx zpy abs absx absy indx indy
    'ADC': (0x69, 0x65, 0x75, None, 0x6D, 0x7D, 0x79, None, 0x71),
    'AND': (0x29, 0x25, 0x35, None, 0x2D, 0x3D, 0x39, None, 0x31),
    'CMP': (0xC9, 0xC5, 0xD5, None, 0xCD, 0xDD, 0xD9, None, 0xD1),
    'EOR': (0x49, 0x45, 0x55, None, 0x4D, 0x5D, 0x59, None, 0x51),
    'LDA': (0xA9, 0xA5, 0xB5, None, 0xAD, 0xBD, 0xB9, None, 0xB1),
    'ORA': (0x09, 0x05, 0x15, None, 0x0D, 0x1D, 0x19, None, 0x11),
    'SBC': (0xE9, 0xE5, 0xF5, None, 0xED, 0xFD, 0xF9, None, 0xF1),
    'STA': (None, 0x85, 0x95, None, 0x8D, 0x9D, 0x99, None, 0x91),
    'LDX': (0xA2, 0xA6, None, 0xB6, 0xAE, None, 0xBE, None, None),
    'LDY': (0xA0, 0xA4, 0xB4, None, 0xAC, 0xBC, None, None, None),
    'STX': (None, 0x86, None, 0x96, 0x8E, None, None, None, None),
    'STY': (None, 0x84, 0x94, None, 0x8C, None, None, None, None),
    'CPX': (0xE0, 0xE4, None, None, 0xEC, None, None, None, None),
    'CPY': (0xC0, 0xC4, None, None, 0xCC, None, None, None, None),
    'BIT': (None, 0x24, None, None, 0x2C, None, None, None, None),
    'ASL': (None, 0x06, 0x16, None, 0x0E, 0x1E, None, None, None),
    'LSR': (None, 0x46, 0x56, None, 0x4E, 0x5E, None, None, None),
    'ROL': (None, 0x26, 0x36, None, 0x2E, 0x3E, None, None, None),
    'ROR': (None, 0x66, 0x76, None, 0x6E, 0x7E, None, None, None),
    'INC': (None, 0xE6, 0xF6, None, 0xEE, 0xFE, None, None, None),
    'DEC': (None, 0xC6, 0xD6, None, 0xCE, 0xDE, None, None, None),
    'JMP': (None, None, None, None, 0x4C, None, None, None, None),
    'JSR': (None, None, None, None, 0x20, None, None, None, None),
}
ACC = {'ASL': 0x0A, 'LSR': 0x4A, 'ROL': 0x2A, 'ROR': 0x6A}
BRANCH = {'BPL': 0x10, 'BMI': 0x30, 'BVC': 0x50, 'BVS': 0x70,
          'BCC': 0x90, 'BCS': 0xB0, 'BNE': 0xD0, 'BEQ': 0xF0}
IMPLIED = {'CLC': 0x18, 'SEC': 0x38, 'CLI': 0x58, 'SEI': 0x78, 'CLV': 0xB8, 'CLD': 0xD8,
           'SED': 0xF8, 'TAX': 0xAA, 'TXA': 0x8A, 'TAY': 0xA8, 'TYA': 0x98, 'TSX': 0xBA,
           'TXS': 0x9A, 'PHA': 0x48, 'PLA': 0x68, 'PHP': 0x08, 'PLP': 0x28, 'INX': 0xE8,
           'INY': 0xC8, 'DEX': 0xCA, 'DEY': 0x88, 'NOP': 0xEA, 'RTS': 0x60, 'RTI': 0x40,
           'BRK': 0x00}
IGNORED = {'TITLE', 'SEARCH', 'SALL', 'SUBTTL', 'PAGE', 'XLIST', '.XCREF', '.CREF', 'PURGE', 'PRINTX', 'LIST'}
NAME = re.compile(r'[A-Z.$%][A-Z0-9.$%]*')


class Fault(Exception):
    pass


class Assembler:
    def __init__(self, source):
        self.source = source.upper().replace('\r', '').replace('\f', '')
        self.symbols = {}

    def assemble(self):
        before = None
        for _ in range(10):
            self.radix, self.pc, self.memory = 10, 0, {}
            self.macros, self.unique, self.missing = {}, 0, set()
            self.labels = {}
            self.run(self.source)
            if before == self.memory and not self.missing:
                return
            before = self.memory
        raise Fault(f'did not settle; undefined: {sorted(self.missing)}')

    # expressions: < > group, then & !, then * /, then + -
    def value(self, text):
        self.text, self.at = text.strip(), 0
        v = self.sum()
        if self.at != len(self.text):
            raise Fault(f'bad expression {text!r} at {self.at}')
        return v

    def peek(self):
        while self.at < len(self.text) and self.text[self.at] in ' \t':
            self.at += 1
        return self.text[self.at] if self.at < len(self.text) else ''

    def sum(self):
        v = self.product()
        while self.peek() and self.peek() in '+-':
            op = self.peek()
            self.at += 1
            r = self.product()
            v = v + r if op == '+' else v - r
        return v

    def product(self):
        v = self.logic()
        while self.peek() and self.peek() in '*/':
            op = self.peek()
            self.at += 1
            r = self.logic()
            v = v * r if op == '*' else v // r
        return v

    def logic(self):
        v = self.atom()
        while self.peek() and self.peek() in '&!':
            op = self.peek()
            self.at += 1
            r = self.atom()
            v = v & r if op == '&' else v | r
        return v

    def atom(self):
        c = self.peek()
        if c == '-':
            self.at += 1
            return -self.atom()
        if c == '<':
            self.at += 1
            v = self.sum()
            if self.peek() != '>':
                raise Fault(f'unclosed < in {self.text!r}')
            self.at += 1
            return v
        if c == '"':
            end = self.text.index('"', self.at + 1)
            v = ord(self.text[self.at + 1:end])
            self.at = end + 1
            return v
        m = re.compile(r'\^([OD])(\d+)').match(self.text, self.at)
        if m:
            self.at = m.end()
            return int(m[2], 8 if m[1] == 'O' else 10)
        m = re.compile(r'\d+').match(self.text, self.at)
        if m:
            self.at = m.end()
            v = 0  # not int(): the source writes 8*ADDPRC in the octal part, meaning 8
            for digit in m[0]:
                v = v * self.radix + int(digit)
            return v
        m = NAME.match(self.text, self.at)
        if not m:
            raise Fault(f'bad expression {self.text!r}')
        self.at = m.end()
        name = m[0][:6]  # MACRO-10 names have six significant characters
        if name == '.':
            return self.pc
        if name not in self.symbols:
            self.missing.add(name)
            return 0x7000
        return self.symbols[name]

    def emit(self, *data):
        for b in data:
            if self.pc in self.memory:
                raise Fault(f'overlap at {self.pc:04X}')
            self.memory[self.pc] = b & 0xFF
            self.pc += 1

    @staticmethod
    def group(text, i):
        """The body of the < > that opens at i, and the index after it."""
        depth, j = 0, i
        while True:
            if j >= len(text):
                raise Fault('unclosed <: ' + text[i:i + 60])
            if text[j] == '<':
                depth += 1
            elif text[j] == '>':
                depth -= 1
                if depth == 0:
                    return text[i + 1:j], j + 1
            j += 1

    def run(self, s):
        i = 0
        while i < len(s):
            c = s[i]
            if c in ' \t\n':
                i += 1
                continue
            if c == ';':
                i = self.line_end(s, i)
                continue
            try:
                i = self.statement(s, i)
            except (Fault, ValueError, IndexError, KeyError) as e:
                if isinstance(e, Fault) and str(e).startswith('near'):
                    raise
                raise Fault(f'near {s[i:self.line_end(s, i)]!r}: {e!r}') from e

    @staticmethod
    def line_end(s, i):
        j = s.find('\n', i)
        return len(s) if j < 0 else j

    @staticmethod
    def operand(s, i):
        """The rest of the statement: up to a comment or the line's end."""
        j, quoted = i, False
        while j < len(s) and s[j] != '\n' and (quoted or s[j] != ';'):
            if s[j] == '"':
                quoted = not quoted
            j += 1
        return s[i:j].strip(), j

    def statement(self, s, i):
        m = NAME.match(s, i)
        if not m:
            text, j = self.operand(s, i)
            self.emit(self.value(text))
            return j
        name, j = m[0], m.end()
        k = j
        while k < len(s) and s[k] in ' \t':
            k += 1
        if s.startswith(':', k):
            k += 1
            while k < len(s) and s[k] in ':!':
                k += 1
            if name[:6] in self.labels:
                raise Fault(f'label {name} twice')
            self.labels[name[:6]] = self.symbols[name[:6]] = self.pc
            return k
        if s.startswith('=', k):
            text, end = self.operand(s, k + 1 + s.startswith('==', k))
            self.symbols[name[:6]] = self.value(text)
            return end
        if name in ('IFE', 'IFN', 'IFNDEF', 'REPEAT'):
            comma = s.index(',', j)
            opens = s.index('<', comma)
            body, end = self.group(s, opens)
            arg = s[j:comma].strip()
            if name == 'IFNDEF':
                times = arg[:6] not in self.symbols
            elif name == 'REPEAT':
                times = self.value(arg)
            else:
                times = (self.value(arg) == 0) == (name == 'IFE')
            for _ in range(int(times)):
                self.run(body)
            return end
        if name in ('IF1', 'IF2'):  # messages and symbol clean-up only
            return self.group(s, s.index('<', j))[1]
        if name == 'DEFINE':
            m = re.compile(r'\s*([A-Z0-9]+)\s*(?:\(([^)]*)\))?\s*,\s*(?=<)').match(s, j)
            body, end = self.group(s, m.end())
            self.macros[m[1]] = ([a for a in (m[2] or '').split(',') if a], body)
            return end
        if name == 'COMMENT':
            return s.index(s[k], k + 1) + 1
        if name in IGNORED:
            return self.line_end(s, i)
        if name == 'RADIX':
            text, end = self.operand(s, j)
            self.radix = int(text)
            return end
        if name in ('DT', 'DC'):
            text, end = self.operand(s, j)
            text = text.strip('()')
            if text[0] != '"' or text[-1] != '"':
                raise Fault(f'bad string {text!r}')
            data = [ord(c) for c in text[1:-1]]
            if name == 'DC':
                data[-1] |= 0x80
            self.emit(*data)
            return end
        if name in self.macros:
            return self.expand(name, s, j)
        text, end = self.operand(s, j)
        self.instruction(name, text)
        return end

    def expand(self, name, s, j):
        params, body = self.macros[name]
        text, end = self.operand(s, j)
        if params:
            if text.startswith('(') and text.endswith(')'):
                text = text[1:-1]
            for p in params:
                body = re.sub(rf'(?<![A-Z0-9.$%]){p}(?![A-Z0-9.$%])', lambda _: text, body)
        if '%' in body:
            self.unique += 1
            body = body.replace('%Q', f'%{self.unique}')
        self.run(body)
        return end

    def instruction(self, op, text):
        if op == 'ORG':
            self.pc = self.value(text)
        elif op == 'BLOCK':
            self.pc += self.value(text)
        elif op == 'EXP':
            self.emit(*[self.value(t) for t in text.split(',')])
        elif op == 'END':
            pass
        elif op == 'XWD':  # the PDP-10 word's right half is the byte
            self.emit(self.value(text.split(',')[1]))
        elif op == 'ADR':
            v = self.value(text.strip('()'))
            self.emit(v, v >> 8)
        elif op in IMPLIED and not text:
            self.emit(IMPLIED[op])
        elif op in BRANCH:
            d = self.value(text) - self.pc - 2
            if not -128 <= d <= 127 and not self.missing:
                raise Fault(f'branch too far: {d}')
            self.emit(BRANCH[op], d)
        elif op == 'JMPD':
            v = self.value(text)
            self.emit(0x6C, v, v >> 8)
        elif op in ACC and text in ('A', 'A,'):
            self.emit(ACC[op])
        elif op in OPS:
            self.memory_op(OPS[op], text)
        elif op.endswith('I') and op[:-1] in OPS:
            v = self.value(text)
            if not -256 < v < 256 and not self.missing:
                raise Fault(f'immediate {v}')
            self.emit(OPS[op[:-1]][0], v)
        elif op.endswith('DY') and op[:-2] in OPS:
            v = self.value(text)
            if v > 255 and not self.missing:
                raise Fault(f'pointer {v:04X} is not in page zero')
            self.emit(OPS[op[:-2]][8], v)
        elif not text:
            self.emit(self.value(op))
        elif text[0] in '+-*/&!':
            self.emit(self.value(op + text))
        else:
            raise Fault(f'unknown operation {op}')

    def memory_op(self, codes, text):
        index = 0
        m = re.search(r',([XY]),?$', text)
        if m:
            index, text = 1 + 'XY'.index(m[1]), text[:m.start()]
        v = self.value(text)
        if 0 <= v < 256 and codes[1 + index] is not None:
            self.emit(codes[1 + index], v)
        elif codes[4 + index] is not None:
            self.emit(codes[4 + index], v, v >> 8)
        else:
            raise Fault('no such addressing mode')


def main():
    a = Assembler(open(sys.argv[1], encoding='ascii', errors='replace').read())
    a.assemble()
    start = a.symbols['ROMLOC']
    top = max(a.memory) + 1
    image = bytes(a.memory.get(n, 0) for n in range(start, top))
    open(sys.argv[2], 'wb').write(image)
    if len(sys.argv) > 3:
        with open(sys.argv[3], 'w') as f:
            for name, v in sorted(a.labels.items(), key=lambda p: p[1]):
                if not name.startswith('%'):
                    f.write(f'{v:04X} {name}\n')
    page0 = max(n for n in a.memory if n < 0x100)
    print(f'{len(image)} bytes, ${start:04X}-${top - 1:04X}, INIT ${a.symbols["INIT"]:04X}, '
          f'page zero to ${page0:02X}')


if __name__ == '__main__':
    main()
