#!/usr/bin/env python3
"""Diyanet Kur'an Portali Elifba mufredatini Salah icin yapilandirilmis veriye cevirir ve seslerini hazirlar.

KURAL: indirilen JS CALISTIRILMAZ (node/bun/eval yok). Kaynak metin olarak okunur; veri ureten kisim (sabitler ve karo
ureten fonksiyonlar) bu dosyadaki kucuk bir JS alt-kumesi yorumlayicisiyla (yalniz saf veri ifadeleri: dizi/nesne/
sablon metni/ok fonksiyonu/for dongusu; dosya, ag, modul erisimi YOK) degerlendirilir. Yorumlayici Python'dadir.

Asamalar (hepsi `python3 -I gen-diyanet-elifba.py <asama>`):
  extract   JSON'u uretir (ios/Salah/Resources/diyanet-elifba.json), ses listesini yazar
  head      ses yollarini HEAD ile dogrular (en fazla 4 es zamanli), sonucu onbellege yazar
  download  dogrulanan mp3'leri indirir
  convert   mp3 -> AAC mono m4a (kirpma + loudnorm), ios/Salah/Resources/diyanet/
  map       mevcut elifba.json ogelerini Diyanet karolariyla eslestirir (rapor)
  report    ozet sayilar

Girdi klasoru: SCRATCH (asagida). Cikti: ios/Salah/Resources/diyanet-elifba.json ve diyanet/*.m4a.
"""
import json
import os
import re
import sys
import time
import unicodedata
from concurrent.futures import ThreadPoolExecutor

sys.setrecursionlimit(20000)

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
WORK = os.path.join(ROOT, "scratchpad-learn", "diyanet")
# Diyanet kaynak dosyalari (indirilmis JS ve dil dosyalari) kalici kopyada.
SCRATCH = os.path.join(WORK, "kaynak")
SRC_JS = os.path.join(SCRATCH, "chunk-index-rL5b2eh5.js")
OUT_JSON = os.path.join(ROOT, "ios", "Salah", "Resources", "diyanet-elifba.json")
# Sesler uygulamaya gomulmez: m4a burada uretilir, `pack` iki indirme paketi yapar (web-salah/public/packs).
OUT_SOUND = os.path.join(WORK, "m4a")
PACK_DIR = os.path.join(ROOT, "web-salah", "public", "packs")
PACKS_JSON = os.path.join(ROOT, "ios", "Salah", "Resources", "diyanet-packs.json")
RAW_SOUND = os.path.join(WORK, "sound")
VERIFY_JSON = os.path.join(WORK, "head-sonuc.json")
SOUND_LIST = os.path.join(WORK, "ses-listesi.json")
MAP_REPORT = os.path.join(WORK, "esleme-raporu.json")
BASE = "https://kuran.diyanet.gov.tr"
UA = "Mozilla/5.0 (data-import)"
BITRATE = os.environ.get("DIYANET_BITRATE", "32k")


# --------------------------------------------------------------------------------------------------------------------
# Kucuk JS alt-kumesi yorumlayicisi (yalniz veri ifadeleri)
# --------------------------------------------------------------------------------------------------------------------
class Undef:
    def __repr__(self):
        return "undefined"

    def __bool__(self):
        return False


UNDEF = Undef()
PUNCT = ["...", "===", "!==", "=>", "==", "!=", "<=", ">=", "&&", "||", "??", "?.", "++", "--", "+=", "-=", "*=", "/=",
         "(", ")", "[", "]", "{", "}", ",", ";", ":", "?", ".", "=", "<", ">", "+", "-", "*", "/", "%", "!"]
ESC = {"n": "\n", "t": "\t", "r": "\r", "b": "\b", "f": "\f", "v": "\v", "0": "\0"}


class Tok:
    __slots__ = ("t", "v", "extra")

    def __init__(self, t, v, extra=None):
        self.t, self.v, self.extra = t, v, extra

    def __repr__(self):
        return f"{self.t}:{self.v!r}"


def read_escape(src, i):
    """src[i] == '\\' ; (karakter, yeni i) dondurur."""
    c = src[i + 1]
    if c == "u":
        if src[i + 2] == "{":
            j = src.index("}", i)
            return chr(int(src[i + 3:j], 16)), j + 1
        return chr(int(src[i + 2:i + 6], 16)), i + 6
    if c == "x":
        return chr(int(src[i + 2:i + 4], 16)), i + 4
    if c == "\n":
        return "", i + 2
    return ESC.get(c, c), i + 2


def tokenize(src, i=0, until_brace=False):
    """Belirteclere ayirir. until_brace: sablon ${...} icinde eslesmeyen '}' gorunce durur; (tokenlar, i) dondurur."""
    toks = []
    n = len(src)
    depth = 0
    while i < n:
        c = src[i]
        if c in " \t\r\n":
            i += 1
        elif src.startswith("/*", i):
            i = src.index("*/", i) + 2
        elif src.startswith("//", i):
            i = src.index("\n", i)
        elif c == '"' or c == "'":
            q = c
            i += 1
            buf = []
            while src[i] != q:
                if src[i] == "\\":
                    ch, i = read_escape(src, i)
                    buf.append(ch)
                else:
                    buf.append(src[i])
                    i += 1
            i += 1
            toks.append(Tok("str", "".join(buf)))
        elif c == "`":
            i += 1
            strs, exprs, buf = [], [], []
            while src[i] != "`":
                if src[i] == "\\":
                    ch, i = read_escape(src, i)
                    buf.append(ch)
                elif src.startswith("${", i):
                    strs.append("".join(buf))
                    buf = []
                    sub, i = tokenize(src, i + 2, True)
                    exprs.append(sub)
                else:
                    buf.append(src[i])
                    i += 1
            i += 1
            strs.append("".join(buf))
            toks.append(Tok("tpl", strs, exprs))
        elif c.isdigit() or (c == "." and i + 1 < n and src[i + 1].isdigit()):
            m = re.compile(r"\d*\.?\d+(?:[eE][+-]?\d+)?").match(src, i)
            s = m.group(0)
            toks.append(Tok("num", float(s) if ("." in s or "e" in s.lower()) else int(s)))
            i = m.end()
        elif c.isalpha() or c in "_$":
            m = re.compile(r"[A-Za-z_$][\w$]*", re.UNICODE).match(src, i)
            toks.append(Tok("id", m.group(0)))
            i = m.end()
        else:
            if c == "{":
                depth += 1
            elif c == "}":
                if until_brace and depth == 0:
                    return toks, i + 1
                depth -= 1
            for p in PUNCT:
                if src.startswith(p, i):
                    toks.append(Tok("p", p))
                    i += len(p)
                    break
            else:
                raise SyntaxError(f"beklenmeyen karakter {c!r} @ {i}: {src[max(0, i - 40):i + 40]!r}")
    if until_brace:
        raise SyntaxError("sablon kapanmadi")
    toks.append(Tok("eof", None))
    return toks


class Parser:
    BIN = {"??": 1, "||": 2, "&&": 3, "==": 4, "!=": 4, "===": 4, "!==": 4, "<": 5, ">": 5, "<=": 5, ">=": 5,
           "+": 6, "-": 6, "*": 7, "/": 7, "%": 7}
    ASSIGN = {"=", "+=", "-=", "*=", "/="}

    def __init__(self, toks):
        self.toks = toks if toks and toks[-1].t == "eof" else toks + [Tok("eof", None)]
        self.i = 0

    # yardimcilar
    def peek(self, k=0):
        return self.toks[min(self.i + k, len(self.toks) - 1)]

    def next(self):
        t = self.toks[self.i]
        self.i += 1
        return t

    def is_p(self, v, k=0):
        t = self.peek(k)
        return t.t == "p" and t.v == v

    def is_id(self, v, k=0):
        t = self.peek(k)
        return t.t == "id" and t.v == v

    def eat_p(self, v):
        if self.is_p(v):
            self.i += 1
            return True
        return False

    def expect_p(self, v):
        t = self.next()
        if not (t.t == "p" and t.v == v):
            raise SyntaxError(f"'{v}' bekleniyordu, gelen {t}; baglam: {self.toks[max(0, self.i - 8):self.i + 4]}")

    # deyimler
    def program(self):
        out = []
        while self.peek().t != "eof":
            out.append(self.statement())
        return out

    def statement(self):
        t = self.peek()
        if t.t == "p" and t.v == ";":
            self.i += 1
            return ("empty",)
        if t.t == "p" and t.v == "{":
            return self.block()
        if t.t == "id":
            if t.v in ("const", "let", "var"):
                d = self.decl()
                self.eat_p(";")
                return d
            if t.v == "function":
                self.i += 1
                name = self.next().v
                params, body = self.func_rest()
                return ("fundecl", name, params, body)
            if t.v == "return":
                self.i += 1
                if self.is_p(";") or self.is_p("}") or self.peek().t == "eof":
                    self.eat_p(";")
                    return ("return", None)
                e = self.expr()
                self.eat_p(";")
                return ("return", e)
            if t.v == "if":
                self.i += 1
                self.expect_p("(")
                c = self.expr()
                self.expect_p(")")
                a = self.statement()
                b = None
                if self.is_id("else"):
                    self.i += 1
                    b = self.statement()
                return ("if", c, a, b)
            if t.v == "for":
                return self.for_stmt()
            if t.v == "continue":
                self.i += 1
                self.eat_p(";")
                return ("continue",)
            if t.v == "break":
                self.i += 1
                self.eat_p(";")
                return ("break",)
        e = self.expr()
        self.eat_p(";")
        return ("expr", e)

    def block(self):
        self.expect_p("{")
        out = []
        while not self.is_p("}"):
            out.append(self.statement())
        self.i += 1
        return ("block", out)

    def pattern(self):
        if self.is_p("["):
            self.i += 1
            items = []
            while not self.is_p("]"):
                if self.is_p(","):
                    self.i += 1
                    items.append(None)
                    continue
                items.append(self.pattern())
                self.eat_p(",")
            self.i += 1
            return ("arrpat", items)
        return ("name", self.next().v)

    def decl(self):
        self.next()  # const/let/var
        items = []
        while True:
            pat = self.pattern()
            init = None
            if self.eat_p("="):
                init = self.assign()
            items.append((pat, init))
            if not self.eat_p(","):
                break
        return ("decl", items)

    def for_stmt(self):
        self.i += 1
        self.expect_p("(")
        init = None
        if self.is_id("const") or self.is_id("let") or self.is_id("var"):
            save = self.i
            self.i += 1
            pat = self.pattern()
            if self.is_id("of"):
                self.i += 1
                it = self.expr()
                self.expect_p(")")
                return ("forof", pat, it, self.statement())
            self.i = save
            init = self.decl()
        elif not self.is_p(";"):
            init = ("expr", self.expr())
        self.expect_p(";")
        cond = None if self.is_p(";") else self.expr()
        self.expect_p(";")
        upd = None if self.is_p(")") else self.expr()
        self.expect_p(")")
        return ("for", init, cond, upd, self.statement())

    def func_rest(self):
        self.expect_p("(")
        params = self.params()
        body = self.block()
        return params, body

    def params(self):
        params = []
        while not self.is_p(")"):
            pat = self.pattern()
            dflt = None
            if self.eat_p("="):
                dflt = self.assign()
            params.append((pat, dflt))
            self.eat_p(",")
        self.i += 1
        return params

    # ifadeler
    def expr(self):
        e = self.assign()
        if self.is_p(","):
            items = [e]
            while self.eat_p(","):
                items.append(self.assign())
            return ("seq", items)
        return e

    def arrow_ahead(self):
        t = self.peek()
        if t.t == "id" and self.is_p("=>", 1):
            return True
        if t.t == "p" and t.v == "(":
            depth, k = 0, 0
            while True:
                tk = self.peek(k)
                if tk.t == "eof":
                    return False
                if tk.t == "p" and tk.v == "(":
                    depth += 1
                elif tk.t == "p" and tk.v == ")":
                    depth -= 1
                    if depth == 0:
                        return self.is_p("=>", k + 1)
                k += 1
        return False

    def assign(self):
        if self.arrow_ahead():
            if self.peek().t == "id":
                params = [(("name", self.next().v), None)]
            else:
                self.expect_p("(")
                params = self.params()
            self.expect_p("=>")
            if self.is_p("{"):
                return ("func", params, self.block(), False)
            return ("func", params, self.assign(), True)
        lhs = self.ternary()
        t = self.peek()
        if t.t == "p" and t.v in self.ASSIGN:
            self.i += 1
            return ("assign", t.v, lhs, self.assign())
        return lhs

    def ternary(self):
        c = self.binary(1)
        if self.is_p("?") and not self.is_p(".", 1):
            self.i += 1
            a = self.assign()
            self.expect_p(":")
            b = self.assign()
            return ("cond", c, a, b)
        return c

    def binary(self, minp):
        left = self.unary()
        while True:
            t = self.peek()
            if t.t == "p" and t.v in self.BIN and self.BIN[t.v] >= minp:
                p = self.BIN[t.v]
                self.i += 1
                right = self.binary(p + 1)
                left = ("bin", t.v, left, right)
            else:
                return left

    def unary(self):
        t = self.peek()
        if t.t == "p" and t.v in ("!", "-", "+"):
            self.i += 1
            return ("un", t.v, self.unary())
        if t.t == "p" and t.v in ("++", "--"):
            self.i += 1
            return ("update", t.v, self.unary(), True)
        if t.t == "id" and t.v in ("typeof", "void"):
            self.i += 1
            return ("un", t.v, self.unary())
        e = self.postfix()
        t = self.peek()
        if t.t == "p" and t.v in ("++", "--"):
            self.i += 1
            return ("update", t.v, e, False)
        return e

    def postfix(self):
        e = self.primary()
        while True:
            if self.is_p("."):
                self.i += 1
                e = ("member", e, ("lit", self.next().v), False)
            elif self.is_p("?."):
                self.i += 1
                if self.is_p("("):
                    self.i += 1
                    e = ("call", e, self.args(), True)
                elif self.is_p("["):
                    self.i += 1
                    k = self.expr()
                    self.expect_p("]")
                    e = ("member", e, k, True)
                else:
                    e = ("member", e, ("lit", self.next().v), True)
            elif self.is_p("["):
                self.i += 1
                k = self.expr()
                self.expect_p("]")
                e = ("member", e, k, False)
            elif self.is_p("("):
                self.i += 1
                e = ("call", e, self.args(), False)
            else:
                return e

    def args(self):
        out = []
        while not self.is_p(")"):
            if self.eat_p("..."):
                out.append(("spread", self.assign()))
            else:
                out.append(self.assign())
            self.eat_p(",")
        self.i += 1
        return out

    def primary(self):
        t = self.next()
        if t.t == "num":
            return ("lit", t.v)
        if t.t == "str":
            return ("lit", t.v)
        if t.t == "tpl":
            return ("tpl", t.v, [Parser(sub).expr() for sub in t.extra])
        if t.t == "id":
            if t.v == "true":
                return ("lit", True)
            if t.v == "false":
                return ("lit", False)
            if t.v == "null":
                return ("lit", None)
            if t.v == "undefined":
                return ("lit", UNDEF)
            if t.v == "function":
                raise SyntaxError("function ifadesi desteklenmiyor")
            return ("id", t.v)
        if t.t == "p":
            if t.v == "(":
                e = self.expr()
                self.expect_p(")")
                return e
            if t.v == "[":
                items = []
                while not self.is_p("]"):
                    if self.eat_p("..."):
                        items.append(("spread", self.assign()))
                    else:
                        items.append(self.assign())
                    self.eat_p(",")
                self.i += 1
                return ("arr", items)
            if t.v == "{":
                props = []
                while not self.is_p("}"):
                    if self.eat_p("..."):
                        props.append(("spread", self.assign()))
                    else:
                        k = self.next()
                        if k.t == "p" and k.v == "[":
                            key = self.assign()
                            self.expect_p("]")
                        else:
                            key = ("lit", k.v)
                        if self.eat_p(":"):
                            props.append(("kv", key, self.assign()))
                        else:
                            props.append(("kv", key, ("id", k.v)))
                    self.eat_p(",")
                self.i += 1
                return ("obj", props)
        raise SyntaxError(f"beklenmeyen belirtec {t} baglam: {self.toks[max(0, self.i - 8):self.i + 4]}")


class Env:
    def __init__(self, parent=None):
        self.vars = {}
        self.parent = parent

    def lookup(self, name):
        e = self
        while e:
            if name in e.vars:
                return e.vars[name]
            e = e.parent
        raise NameError(f"tanimsiz: {name}")

    def assign(self, name, val):
        e = self
        while e:
            if name in e.vars:
                e.vars[name] = val
                return
            e = e.parent
        raise NameError(f"tanimsiz atama: {name}")


class Func:
    def __init__(self, params, body, env, is_expr):
        self.params, self.body, self.env, self.is_expr = params, body, env, is_expr


class Return(Exception):
    def __init__(self, v):
        self.v = v


class Continue(Exception):
    pass


class Break(Exception):
    pass


def truthy(v):
    if v is None or v is UNDEF or v is False:
        return False
    if isinstance(v, (int, float)) and not isinstance(v, bool):
        return v != 0 and v == v
    if isinstance(v, str):
        return v != ""
    return True


def num_str(v):
    if isinstance(v, float) and v == int(v):
        return str(int(v))
    return str(v)


def to_str(v):
    if isinstance(v, str):
        return v
    if v is True:
        return "true"
    if v is False:
        return "false"
    if v is None:
        return "null"
    if v is UNDEF:
        return "undefined"
    if isinstance(v, (int, float)):
        return num_str(v)
    if isinstance(v, list):
        return ",".join("" if x is None or x is UNDEF else to_str(x) for x in v)
    return "[object Object]"


def loose_eq(a, b):
    if a is None or a is UNDEF:
        return b is None or b is UNDEF
    if b is None or b is UNDEF:
        return False
    return strict_eq(a, b)


def strict_eq(a, b):
    if isinstance(a, bool) != isinstance(b, bool):
        return False
    if isinstance(a, (int, float)) and isinstance(b, (int, float)):
        return a == b
    if type(a) != type(b):
        return False
    if isinstance(a, (list, dict)):
        return a is b
    return a == b


class Interp:
    def __init__(self):
        self.glob = Env()
        self.glob.vars["Math"] = {
            "floor": lambda x: int(x // 1), "ceil": lambda x: -int((-x) // 1), "min": min, "max": max, "abs": abs,
        }

    # ---- kosum
    def run(self, stmts, env=None):
        env = env or self.glob
        self.hoist(stmts, env)
        for s in stmts:
            self.exec(s, env)

    def hoist(self, stmts, env):
        for s in stmts:
            if s[0] == "fundecl":
                env.vars[s[1]] = Func(s[2], s[3], env, False)

    def bind(self, pat, val, env):
        if pat[0] == "name":
            env.vars[pat[1]] = val
        else:
            seq = list(val)
            for i, p in enumerate(pat[1]):
                if p is not None:
                    self.bind(p, seq[i] if i < len(seq) else UNDEF, env)

    def exec(self, s, env):
        k = s[0]
        if k == "expr":
            self.ev(s[1], env)
        elif k == "decl":
            for pat, init in s[1]:
                self.bind(pat, self.ev(init, env) if init is not None else UNDEF, env)
        elif k == "fundecl":
            env.vars[s[1]] = Func(s[2], s[3], env, False)
        elif k == "return":
            raise Return(self.ev(s[1], env) if s[1] is not None else UNDEF)
        elif k == "if":
            if truthy(self.ev(s[1], env)):
                self.exec(s[2], env)
            elif s[3] is not None:
                self.exec(s[3], env)
        elif k == "block":
            inner = Env(env)
            self.hoist(s[1], inner)
            for st in s[1]:
                self.exec(st, inner)
        elif k == "for":
            loop = Env(env)
            if s[1] is not None:
                self.exec(s[1], loop)
            while s[2] is None or truthy(self.ev(s[2], loop)):
                try:
                    self.exec(s[4], loop)
                except Continue:
                    pass
                except Break:
                    break
                if s[3] is not None:
                    self.ev(s[3], loop)
        elif k == "forof":
            for item in list(self.ev(s[2], env)):
                loop = Env(env)
                self.bind(s[1], item, loop)
                try:
                    self.exec(s[3], loop)
                except Continue:
                    pass
                except Break:
                    break
        elif k == "continue":
            raise Continue()
        elif k == "break":
            raise Break()
        elif k == "empty":
            pass
        else:
            raise RuntimeError(f"bilinmeyen deyim {k}")

    def call(self, f, args):
        if callable(f) and not isinstance(f, Func):
            return f(*args)
        if not isinstance(f, Func):
            raise TypeError(f"cagrilamaz: {f!r}")
        env = Env(f.env)
        for i, (pat, dflt) in enumerate(f.params):
            v = args[i] if i < len(args) else UNDEF
            if v is UNDEF and dflt is not None:
                v = self.ev(dflt, env)
            self.bind(pat, v, env)
        if f.is_expr:
            return self.ev(f.body, env)
        try:
            self.exec(f.body, env)
        except Return as r:
            return r.v
        return UNDEF

    def ev_args(self, args, env):
        out = []
        for a in args:
            if isinstance(a, tuple) and a[0] == "spread":
                out.extend(self.ev(a[1], env))
            else:
                out.append(self.ev(a, env))
        return out

    def get(self, o, key):
        if o is None or o is UNDEF:
            raise TypeError(f"undefined/null uzerinde ozellik: {key}")
        if isinstance(o, list):
            if key == "length":
                return len(o)
            if isinstance(key, (int, float)):
                i = int(key)
                return o[i] if 0 <= i < len(o) else UNDEF
            return self.array_method(o, key)
        if isinstance(o, str):
            if key == "length":
                return len(o)
            if isinstance(key, (int, float)):
                i = int(key)
                return o[i] if 0 <= i < len(o) else UNDEF
            return self.string_method(o, key)
        if isinstance(o, dict):
            return o.get(key, UNDEF)
        raise TypeError(f"ozellik okunamadi: {type(o)} {key}")

    def array_method(self, arr, name):
        c = self.call
        m = {
            "map": lambda f: [c(f, [x, i, arr]) for i, x in enumerate(arr)],
            "filter": lambda f: [x for i, x in enumerate(arr) if truthy(c(f, [x, i, arr]))],
            "slice": lambda a=0, b=None: arr[a:b] if (b is None or b is UNDEF) else arr[a:b],
            "concat": lambda *xs: arr + [y for x in xs for y in (x if isinstance(x, list) else [x])],
            "push": lambda *xs: (arr.extend(xs), len(arr))[1],
            "find": lambda f: next((x for i, x in enumerate(arr) if truthy(c(f, [x, i, arr]))), UNDEF),
            "findIndex": lambda f: next((i for i, x in enumerate(arr) if truthy(c(f, [x, i, arr]))), -1),
            "includes": lambda v: any(strict_eq(v, x) for x in arr),
            "indexOf": lambda v: next((i for i, x in enumerate(arr) if strict_eq(v, x)), -1),
            "flatMap": lambda f: [y for i, x in enumerate(arr) for y in
                                  (lambda r: r if isinstance(r, list) else [r])(c(f, [x, i, arr]))],
            "join": lambda sep=",": sep.join(to_str(x) for x in arr),
            "entries": lambda: [[i, x] for i, x in enumerate(arr)],
            "some": lambda f: any(truthy(c(f, [x, i, arr])) for i, x in enumerate(arr)),
        }
        if name not in m:
            raise AttributeError(f"dizi yontemi desteklenmiyor: {name}")
        return m[name]

    def string_method(self, s, name):
        m = {
            "includes": lambda v: v in s,
            "slice": lambda a=0, b=None: s[a:b] if (b is None or b is UNDEF) else s[a:b],
            "startsWith": lambda v: s.startswith(v),
            "endsWith": lambda v: s.endswith(v),
            "trim": lambda: s.strip(),
            "indexOf": lambda v: s.find(v),
        }
        if name not in m:
            raise AttributeError(f"metin yontemi desteklenmiyor: {name}")
        return m[name]

    def add(self, a, b):
        if isinstance(a, str) or isinstance(b, str) or isinstance(a, (list, dict)) or isinstance(b, (list, dict)):
            return to_str(a) + to_str(b)
        return a + b

    def ev(self, e, env):
        k = e[0]
        if k == "lit":
            return e[1]
        if k == "id":
            return env.lookup(e[1])
        if k == "tpl":
            out = [e[1][0]]
            for i, sub in enumerate(e[2]):
                out.append(to_str(self.ev(sub, env)))
                out.append(e[1][i + 1])
            return "".join(out)
        if k == "arr":
            return self.ev_args(e[1], env)
        if k == "obj":
            o = {}
            for p in e[1]:
                if p[0] == "spread":
                    v = self.ev(p[1], env)
                    if isinstance(v, dict):
                        o.update(v)
                else:
                    key = self.ev(p[1], env)
                    o[key if isinstance(key, str) else to_str(key)] = self.ev(p[2], env)
            return o
        if k == "member":
            o = self.ev(e[1], env)
            if e[3] and (o is None or o is UNDEF):
                return UNDEF
            return self.get(o, self.ev(e[2], env))
        if k == "call":
            fn = e[1]
            if fn[0] == "member":
                o = self.ev(fn[1], env)
                if fn[3] and (o is None or o is UNDEF):
                    return UNDEF
                f = self.get(o, self.ev(fn[2], env))
            else:
                f = self.ev(fn, env)
            if e[3] and (f is None or f is UNDEF):
                return UNDEF
            return self.call(f, self.ev_args(e[2], env))
        if k == "func":
            return Func(e[1], e[2], env, e[3])
        if k == "cond":
            return self.ev(e[2], env) if truthy(self.ev(e[1], env)) else self.ev(e[3], env)
        if k == "seq":
            r = UNDEF
            for x in e[1]:
                r = self.ev(x, env)
            return r
        if k == "un":
            op = e[1]
            if op == "typeof":
                v = self.ev(e[2], env)
                return ("undefined" if v is UNDEF else "string" if isinstance(v, str) else
                        "number" if isinstance(v, (int, float)) and not isinstance(v, bool) else
                        "boolean" if isinstance(v, bool) else "function" if isinstance(v, Func) else "object")
            v = self.ev(e[2], env)
            if op == "!":
                return not truthy(v)
            if op == "-":
                return -v
            if op == "+":
                return +v
            if op == "void":
                return UNDEF
        if k == "bin":
            op = e[1]
            if op == "&&":
                a = self.ev(e[2], env)
                return self.ev(e[3], env) if truthy(a) else a
            if op == "||":
                a = self.ev(e[2], env)
                return a if truthy(a) else self.ev(e[3], env)
            if op == "??":
                a = self.ev(e[2], env)
                return self.ev(e[3], env) if (a is None or a is UNDEF) else a
            a, b = self.ev(e[2], env), self.ev(e[3], env)
            if op == "+":
                return self.add(a, b)
            if op == "-":
                return a - b
            if op == "*":
                return a * b
            if op == "/":
                r = a / b
                return int(r) if r == int(r) and isinstance(a, int) and isinstance(b, int) else r
            if op == "%":
                return a % b
            if op == "===":
                return strict_eq(a, b)
            if op == "!==":
                return not strict_eq(a, b)
            if op == "==":
                return loose_eq(a, b)
            if op == "!=":
                return not loose_eq(a, b)
            if op == "<":
                return a < b
            if op == ">":
                return a > b
            if op == "<=":
                return a <= b
            if op == ">=":
                return a >= b
        if k == "assign":
            op, target, rhs = e[1], e[2], e[3]
            val = self.ev(rhs, env)
            if op != "=":
                cur = self.ev(target, env)
                val = {"+=": self.add, "-=": lambda x, y: x - y, "*=": lambda x, y: x * y,
                       "/=": lambda x, y: x / y}[op](cur, val)
            self.store(target, val, env)
            return val
        if k == "update":
            cur = self.ev(e[2], env)
            new = cur + (1 if e[1] == "++" else -1)
            self.store(e[2], new, env)
            return new if e[3] else cur
        raise RuntimeError(f"bilinmeyen ifade {k}")

    def store(self, target, val, env):
        if target[0] == "id":
            env.assign(target[1], val)
        elif target[0] == "member":
            o = self.ev(target[1], env)
            key = self.ev(target[2], env)
            if isinstance(o, dict):
                o[key] = val
            elif isinstance(o, list):
                o[int(key)] = val
            else:
                raise TypeError("atama hedefi gecersiz")
        else:
            raise TypeError("atama hedefi gecersiz")


def load_curriculum():
    """Derlenmis JS'in veri bolumunu (sabitler + karo ureten fonksiyonlar) metin olarak keser ve yorumlar."""
    src = open(SRC_JS, encoding="utf-8").read()
    start = src.index('sn=[{key:"on-soz"')
    end = src.index("function Zi(e,n){")
    region = "const " + src[start:end]
    # sonda ',' ile biten const bildirimi: Yi={...}; Zi'den once zaten ';' ile biter
    stmts = Parser(tokenize(region)).program()
    it = Interp()
    it.run(stmts)
    g = it.glob.vars
    return g["mt"], g["De"]


# --------------------------------------------------------------------------------------------------------------------
# Veri donusumu
# --------------------------------------------------------------------------------------------------------------------
ZW = re.compile("[‌‍]")
BRACES = re.compile(r"[{}]")


def clean_ar(s):
    """Vurgu isaretlerini ({...}) ve sifir genislikli birlestiricileri atar; bosluklari sadelestirir."""
    s = ZW.sub("", s)
    s = BRACES.sub("", s)
    return re.sub(r"[ ]{2,}", " ", s).strip()


def jclean(v):
    if v is UNDEF:
        return None
    if isinstance(v, dict):
        return {k: jclean(x) for k, x in v.items() if x is not UNDEF}
    if isinstance(v, list):
        return [jclean(x) for x in v if x is not UNDEF]
    return v


def load_json(name):
    return json.load(open(os.path.join(SCRATCH, name), encoding="utf-8"))


def sound_dir(lesson):
    if lesson.get("soundBasePath"):
        return lesson["soundBasePath"]
    return f'{lesson["partKey"]}/{lesson["chapterKey"]}/{lesson["lessonKey"]}'


def rel_sound(lesson, name):
    """Paket ici goreli yol (m4a) ve kaynak URL yolu (mp3)."""
    if name is None or name is UNDEF or name == "":
        return None
    return f"diyanet/{sound_dir(lesson)}/{name}.m4a"


def mp3_path(lesson, name):
    ext = "" if "." in name else ".mp3"
    return f"/elifba/data/sound/{sound_dir(lesson)}/{name}{ext}"


class Collector:
    def __init__(self):
        self.sounds = {}  # rel m4a -> {"url": ..., "lesson": ..., "name": ...}

    def add(self, lesson, name):
        if name is None or name is UNDEF or name == "":
            return None
        rel = rel_sound(lesson, name)
        self.sounds.setdefault(rel, {"url": BASE + mp3_path(lesson, name), "lesson": f'{lesson["chapterKey"]}/{lesson["lessonKey"]}',
                                      "name": name})
        return rel


def build_tile(t, lesson, col):
    out = {}
    raw = t.get("arabic", "")
    isar = bool(re.search("[؀-ۿ]", raw))
    if t.get("isHeader") or (raw and not isar):
        # Arapca olmayan karo: aciklama metni ya da sutun basligi (Turkce)
        out["text"] = {"tr": raw}
        out["ar"] = ""
    else:
        out["ar"] = clean_ar(raw)
        if clean_ar(raw) != raw:
            out["arMarked"] = raw
    out["sound"] = col.add(lesson, t.get("sound"))
    out["header"] = bool(t.get("isHeader"))
    for src, dst in (("noSlide", "noSlide"), ("groupBtn", "groupBtn"), ("sibName", "sibName"), ("sibNo", "sibNo"),
                     ("label", "label"), ("image", "image")):
        if t.get(src) is not UNDEF and t.get(src) is not None and src in t:
            v = t[src]
            out[dst] = v
    return out


def build_group(g, lesson, col, ui_tr, ui_en):
    out = {}
    if g.get("type"):
        out["type"] = g["type"]
    if g.get("titleKey"):
        key = g["titleKey"].split(".")[-1]
        out["title"] = {"tr": ui_tr["lesson_groups"][key], "en": ui_en["lesson_groups"][key]}
    elif g.get("title"):
        out["title"] = {"tr": g["title"]}
    if g.get("titleSound"):
        out["titleSound"] = col.add(lesson, g["titleSound"])
    if g.get("preNote"):
        out["preNote"] = {"tr": g["preNote"]}
        if g.get("preNoteSound"):
            out["preNoteSound"] = col.add(lesson, g["preNoteSound"])
    if g.get("note"):
        out["note"] = {"tr": g["note"]}
        if g.get("noteSound"):
            out["noteSound"] = col.add(lesson, g["noteSound"])
    if g.get("ritmik"):
        # "rows": satir ritmik sesleri kullanilir; aksi halde grup icin tek ses dosyasi adidir
        out["ritmik"] = "rows" if g["ritmik"] == "rows" else col.add(lesson, g["ritmik"])
    if g.get("ayetReference"):
        out["reference"] = g["ayetReference"]
    rows = []
    for r in g.get("rows", []):
        row = {"tiles": [build_tile(t, lesson, col) for t in r["tiles"]]}
        if r.get("isGray"):
            row["gray"] = True
        if r.get("ritmikSound"):
            row["ritmikSound"] = col.add(lesson, r["ritmikSound"])
        rows.append(row)
    out["rows"] = rows

    def verse(v):
        return {"number": v.get("number"), "ayetNo": v.get("ayetNo") if v.get("ayetNo") is not UNDEF else None,
                "sound": col.add(lesson, v.get("sound")),
                "ar": clean_ar(" ".join(w["text"] for w in v["words"])),
                "words": [{"ar": clean_ar(w["text"]), "sound": col.add(lesson, w.get("sound"))} for w in v["words"]]}

    if g.get("ayetVerses"):
        out["verses"] = [verse(v) for v in g["ayetVerses"]]
    if g.get("footerVerses"):
        out["footerVerses"] = [verse(v) for v in g["footerVerses"]]
    return out


def build_all():
    mt, De = load_curriculum()
    lessons_tr = load_json("lessons-tr.json")["lessons"]
    lessons_en = load_json("lessons-en.json")["lessons"]
    ui_tr, ui_en = load_json("ui-tr.json"), load_json("ui-en.json")
    by_key = {(l["chapterKey"], l["lessonKey"]): l for l in De}
    col = Collector()
    used = set()
    parts_out = []

    def tr_en(chapter, lesson, field, fallback):
        out = {}
        a = lessons_tr.get(chapter, {}).get(lesson, {}).get(field)
        b = lessons_en.get(chapter, {}).get(lesson, {}).get(field)
        if a is not None:
            out["tr"] = a
        elif fallback:
            out["tr"] = fallback
        if b is not None:
            out["en"] = b
        return out or None

    for pi, part in enumerate(mt):
        pkey = part["key"]
        sb = ui_tr["curriculum_sidebar"], ui_en["curriculum_sidebar"]
        pout = {"key": pkey, "order": pi,
                "intro": pkey == "on-soz-giris",
                "ekler": pkey == "ekler"}
        if f"part_{pkey}" in sb[0]:
            pout["title"] = {"tr": sb[0][f"part_{pkey}"], "en": sb[1][f"part_{pkey}"]}
            pout["description"] = {"tr": sb[0][f"part_{pkey}_description"], "en": sb[1][f"part_{pkey}_description"]}
        if part.get("description"):
            pout["introText"] = {"tr": part["description"]}
        chapters = []
        for ci, ch in enumerate(part["chapters"]):
            ck = ch["key"]
            cout = {"key": ck, "order": ci, "number": ch["number"]}
            t = tr_en(ck, ck, "title", ch.get("title"))
            d = tr_en(ck, ck, "description", None)
            if t:
                cout["title"] = t
            if d:
                cout["description"] = d
            lessons = []
            for li, ls in enumerate(ch["lessons"]):
                lk = ls["key"]
                les = by_key.get((ck, lk))
                if les is None:
                    raise SystemExit(f"ders icerigi yok: {ck}/{lk}")
                used.add((ck, lk))
                lout = {"key": lk, "order": li, "soundBase": sound_dir(les)}
                t = tr_en(ck, lk, "title", les.get("title"))
                d = tr_en(ck, lk, "description", les.get("description"))
                if t:
                    lout["title"] = t
                if d:
                    lout["description"] = d
                if les.get("titleImage"):
                    lout["titleImage"] = les["titleImage"]
                lout["titleSound"] = col.add(les, les.get("titleSound") or "baslik")
                if les.get("descriptionSound"):
                    lout["descriptionSound"] = col.add(les, les["descriptionSound"])
                lout["groups"] = [build_group(g, les, col, ui_tr, ui_en) for g in les["groups"]]
                lessons.append(lout)
            cout["lessons"] = lessons
            chapters.append(cout)
        pout["chapters"] = chapters
        parts_out.append(pout)
    unused = [k for k in by_key if k not in used]
    return {"source": "https://kuran.diyanet.gov.tr/elifba", "note": "Diyanet Kur'an-ı Kerim Portalı; kullanım izni kullanıcı tarafından bildirildi",
            "soundRoot": "diyanet", "parts": parts_out}, col, unused, De


# --------------------------------------------------------------------------------------------------------------------
# Asamalar
# --------------------------------------------------------------------------------------------------------------------
def cmd_extract():
    data, col, unused, De = build_all()
    os.makedirs(WORK, exist_ok=True)
    verify = json.load(open(VERIFY_JSON)) if os.path.exists(VERIFY_JSON) else {}
    data["_soundCount"] = len(col.sounds)
    if verify:
        # dogrulanmayan (404) sesleri JSON'dan ayikla: sound alanlari null olur
        bad = {r for r, v in verify.items() if v.get("status") != 200}
        strip_sounds(data, bad)
    os.makedirs(os.path.dirname(OUT_JSON), exist_ok=True)
    json.dump(data, open(OUT_JSON, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    json.dump(col.sounds, open(SOUND_LIST, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print("ders icerigi kullanilmayan:", unused)
    print("benzersiz ses yolu:", len(col.sounds))
    print("SONRA calistir: python3 ios/scripts/fix-learn-audio.py (karsilastirma sesleri)")


def strip_sounds(node, bad):
    if isinstance(node, dict):
        for k, v in list(node.items()):
            if isinstance(v, str) and v in bad and (k.lower().endswith("sound") or k == "ritmik"):
                node[k] = None
            else:
                strip_sounds(v, bad)
    elif isinstance(node, list):
        for x in node:
            strip_sounds(x, bad)


def quote_url(url):
    """Turkce harfli yollar (mutecaniseyn) icin yuzde kodlama."""
    import urllib.parse
    return urllib.parse.quote(url, safe=":/?=&%")


def http_head(url, tries=3):
    import urllib.request
    for a in range(tries):
        try:
            req = urllib.request.Request(quote_url(url), method="HEAD", headers={"User-Agent": UA})
            with urllib.request.urlopen(req, timeout=30) as r:
                return r.status, int(r.headers.get("Content-Length", 0) or 0), r.headers.get("Content-Type", "")
        except urllib.error.HTTPError as e:
            if e.code in (404, 403, 410):
                return e.code, 0, ""
            time.sleep(1 + a)
        except Exception:
            time.sleep(1 + a)
    return -1, 0, ""


def cmd_head():
    sounds = json.load(open(SOUND_LIST))
    cache = json.load(open(VERIFY_JSON)) if os.path.exists(VERIFY_JSON) else {}
    todo = [r for r in sounds if r not in cache or cache[r]["status"] == -1]
    print("HEAD yapilacak:", len(todo), "onbellekte:", len(cache))

    def one(rel):
        st, ln, ct = http_head(sounds[rel]["url"])
        time.sleep(0.05)
        return rel, {"status": st, "length": ln, "type": ct, "url": sounds[rel]["url"]}

    done = 0
    with ThreadPoolExecutor(max_workers=4) as ex:
        for rel, res in ex.map(one, todo):
            cache[rel] = res
            done += 1
            if done % 200 == 0:
                json.dump(cache, open(VERIFY_JSON, "w"), indent=0)
                print(done, "/", len(todo), flush=True)
    json.dump(cache, open(VERIFY_JSON, "w"), indent=0)
    from collections import Counter
    print(Counter(v["status"] for v in cache.values()))


def cmd_download():
    import urllib.request
    cache = json.load(open(VERIFY_JSON))
    ok = [r for r, v in cache.items() if v["status"] == 200]
    todo = []
    for rel in ok:
        dst = os.path.join(RAW_SOUND, rel[len("diyanet/"):-len(".m4a")] + ".mp3")
        if not os.path.exists(dst) or os.path.getsize(dst) == 0:
            todo.append((rel, dst))
    print("indirilecek:", len(todo), "/", len(ok))

    def one(item):
        rel, dst = item
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        for a in range(3):
            try:
                req = urllib.request.Request(quote_url(cache[rel]["url"]), headers={"User-Agent": UA})
                with urllib.request.urlopen(req, timeout=60) as r:
                    data = r.read()
                open(dst, "wb").write(data)
                time.sleep(0.05)
                return rel, True
            except Exception:
                time.sleep(1 + a)
        return rel, False

    fails, n = [], 0
    with ThreadPoolExecutor(max_workers=4) as ex:
        for rel, okk in ex.map(one, todo):
            n += 1
            if not okk:
                fails.append(rel)
            if n % 200 == 0:
                print(n, "/", len(todo), flush=True)
    print("indirme hatasi:", len(fails), fails[:10])


FILTER = ("silenceremove=start_periods=1:start_duration=0.02:start_threshold=-50dB:start_silence=0.1,areverse,"
          "silenceremove=start_periods=1:start_duration=0.02:start_threshold=-50dB:start_silence=0.1,areverse,"
          "loudnorm=I=-16:TP=-1.5:LRA=11")


def cmd_convert():
    import subprocess
    cache = json.load(open(VERIFY_JSON))
    ok = [r for r, v in cache.items() if v["status"] == 200]
    todo = []
    for rel in ok:
        src = os.path.join(RAW_SOUND, rel[len("diyanet/"):-len(".m4a")] + ".mp3")
        dst = os.path.join(OUT_SOUND, rel[len("diyanet/"):])
        if os.path.exists(src) and (not os.path.exists(dst) or os.path.getsize(dst) == 0):
            todo.append((src, dst))
    print("cevrilecek:", len(todo), "bit hizi:", BITRATE)

    def one(item):
        src, dst = item
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        r = subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-y", "-i", src, "-af", FILTER, "-ac", "1",
                            "-ar", "44100", "-c:a", "aac", "-b:a", BITRATE, dst], capture_output=True, text=True)
        if r.returncode != 0 or not os.path.exists(dst):
            return src, r.stderr[-200:]
        return src, None

    fails = []
    with ThreadPoolExecutor(max_workers=4) as ex:
        for i, (src, err) in enumerate(ex.map(one, todo)):
            if err:
                fails.append((src, err))
            if (i + 1) % 200 == 0:
                print(i + 1, "/", len(todo), flush=True)
    print("donusum hatasi:", len(fails), fails[:5])
    tot, cnt = 0, 0
    for dp, _, fs in os.walk(OUT_SOUND):
        for f in fs:
            if f.endswith(".m4a"):
                cnt += 1
                tot += os.path.getsize(os.path.join(dp, f))
    print(f"m4a dosya: {cnt}  toplam: {tot / 1e6:.1f} MB")


# --------------------------------------------------------------------------------------------------------------------
# Eslesme raporu
# --------------------------------------------------------------------------------------------------------------------
AR_STRIP = re.compile("[ؐ-ًؚ-ٰٟۖ-ۭـ‌‍{}࣓-ࣿ]")


def norm_ar(s):
    s = unicodedata.normalize("NFC", s)
    s = AR_STRIP.sub("", s)
    s = (s.replace("ٱ", "ا").replace("أ", "ا").replace("إ", "ا").replace("آ", "ا").replace("ى", "ي").replace("ئ", "ي")
         .replace("ؤ", "و").replace("ة", "ه").replace("ء", ""))
    return re.sub(r"\s+", "", s)


def cmd_map():
    data = json.load(open(OUT_JSON, encoding="utf-8"))
    el = json.load(open(os.path.join(ROOT, "ios", "Salah", "Resources", "elifba.json"), encoding="utf-8"))
    items = el["items"] if isinstance(el, dict) and "items" in el else el
    # karo dizini: tam (harekeli) ve harekesiz metne gore
    exact, loose = {}, {}
    for p in data["parts"]:
        for c in p["chapters"]:
            for l in c["lessons"]:
                for gi, g in enumerate(l["groups"]):
                    tiles = [t for r in g["rows"] for t in r["tiles"]]
                    for v in g.get("verses", []):
                        tiles.append({"ar": v["ar"], "sound": v["sound"]})
                    for t in tiles:
                        if not t.get("ar") or t.get("header"):
                            continue
                        ref = {"part": p["key"], "chapter": c["key"], "lesson": l["key"], "sound": t.get("sound"), "ar": t["ar"]}
                        exact.setdefault(unicodedata.normalize("NFC", AR_STRIP.sub("", t["ar"]) if False else t["ar"]), []).append(ref)
                        loose.setdefault(norm_ar(t["ar"]), []).append(ref)
    report = {"matched": [], "unmatched": []}
    for it in items:
        iid = it.get("id")
        ar = it.get("arabic") or it.get("ar") or it.get("text") or ""
        cands = exact.get(unicodedata.normalize("NFC", ar)) or []
        kind = "exact"
        if not cands:
            cands = loose.get(norm_ar(ar)) or []
            kind = "loose"
        if cands:
            withsound = [c for c in cands if c["sound"]]
            report["matched"].append({"id": iid, "ar": ar, "match": kind, "count": len(cands),
                                      "best": (withsound or cands)[0], "others": [(c["chapter"] + "/" + c["lesson"]) for c in cands[:6]]})
        else:
            report["unmatched"].append({"id": iid, "ar": ar})
    json.dump(report, open(MAP_REPORT, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print("eslesen:", len(report["matched"]), "eslesmeyen:", len(report["unmatched"]))



def cmd_pack():
    """m4a'lari iki indirme paketine (okuma: onsoz/giris/sonsoz/elifba, tecvid: tecvid+ekler) zipler ve
    uygulamanin okudugu `diyanet-packs.json`u yazar. Paketler web-salah/public/packs (git disi), yayin `bun run deploy`."""
    import hashlib, zipfile
    os.makedirs(PACK_DIR, exist_ok=True)
    groups = {"okuma": ("elifba", "onsoz", "giris", "sonsoz"), "tecvid": ("tecvid",)}
    out = {"version": 1, "source": "https://kuran.diyanet.gov.tr/elifba", "packs": {}}
    for name, tops in groups.items():
        files = []
        for top in tops:
            base = os.path.join(OUT_SOUND, top)
            for dp, _, fs in os.walk(base):
                for f in fs:
                    if f.endswith(".m4a"):
                        full = os.path.join(dp, f)
                        files.append((full, "diyanet/" + os.path.relpath(full, OUT_SOUND)))
        files.sort(key=lambda x: x[1])
        zpath = os.path.join(PACK_DIR, f"diyanet-{name}-v1.zip")
        with zipfile.ZipFile(zpath, "w", compression=zipfile.ZIP_STORED) as z:
            for full, arc in files:
                z.write(full, arc)
        h = hashlib.sha256(open(zpath, "rb").read()).hexdigest()
        size = os.path.getsize(zpath)
        out["packs"][name] = {"url": f"https://salah-app.com/packs/diyanet-{name}-v1.zip", "size": size, "sha256": h, "files": len(files)}
        print(name, len(files), "dosya", round(size / 1e6, 1), "MB", h[:12])
    if os.path.exists(PACKS_JSON):
        with open(PACKS_JSON, encoding="utf-8") as previous:
            prayer = json.load(previous)["packs"].get("prayer")
        if prayer:
            out["packs"]["prayer"] = prayer
    json.dump(out, open(PACKS_JSON, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
    print("yazildi:", PACKS_JSON)

def cmd_report():
    data = json.load(open(OUT_JSON, encoding="utf-8"))
    cache = json.load(open(VERIFY_JSON)) if os.path.exists(VERIFY_JSON) else {}
    tot_l = tot_t = 0
    for p in data["parts"]:
        nl = nt = ns = 0
        for c in p["chapters"]:
            for l in c["lessons"]:
                nl += 1
                for g in l["groups"]:
                    for r in g["rows"]:
                        for t in r["tiles"]:
                            if t.get("header"):
                                continue
                            nt += 1
                            ns += 1 if t.get("sound") else 0
                    for v in g.get("verses", []):
                        nt += 1
                        ns += 1 if v.get("sound") else 0
        print(f'{p["key"]}: bolum {len(p["chapters"])}, ders {nl}, karo {nt}, sesli {ns}')
    print("404:", [r for r, v in cache.items() if v["status"] != 200])


if __name__ == "__main__":
    cmds = {"pack": cmd_pack, "extract": cmd_extract, "head": cmd_head, "download": cmd_download, "convert": cmd_convert,
            "map": cmd_map, "report": cmd_report}
    if len(sys.argv) < 2 or sys.argv[1] not in cmds:
        print(__doc__)
        sys.exit(2)
    cmds[sys.argv[1]]()
