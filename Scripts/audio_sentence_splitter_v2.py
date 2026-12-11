"""Spanish dictation splitter v2; v1 and its exports are not overwritten."""
from __future__ import annotations
import math
import re
import sys
import audio_sentence_splitter as v1

CLOSERS = "\"'”’»›)]}"
ABBR = re.compile(r"(?i)(?<!\w)(?:sr|sra|srta|dr|dra|ud|uds|lic|ing|prof|núm|pág|aprox|etc|ej|av|ee|uu)\.$")
INITIALS = re.compile(r"(?<!\w)(?:[A-ZÁÉÍÓÚÑ]\.)+$")
DECIMAL = re.compile(r"\d\.$")
WORD = re.compile(r"\w", re.UNICODE)
SOFT = 12.0

def end_of_sentence(text, next_text="", gap=0.0):
    text = text.strip().rstrip(CLOSERS).rstrip()
    if not text.endswith(v1.END_MARKS):
        return False
    if not text.endswith(".") or text.endswith("..."):
        return True
    if DECIMAL.search(text) and next_text.lstrip()[:1].isdigit() and gap < .25:
        return False
    if next_text and (ABBR.search(text) or INITIALS.search(text)):
        return gap >= .55 and (next_text.lstrip()[:1].isupper()
                              or next_text.lstrip().startswith(("¿", "¡")))
    return True

def spelling(words):
    return "".join(w[2] for w in words).strip()

def ranges(words):
    """Keep real sentences; split long ones on timed word boundaries."""
    n = len(words)
    i = 0
    while i < n:
        if words[-1][1] - words[i][0] <= SOFT or i+1 == n:
            yield i, n
            break
        options = []
        for j in range(i+1, n):
            length = words[j-1][1] - words[i][0]
            if length > SOFT and j > i+1:
                break
            remain = words[-1][1] - words[j][0]
            gap = max(0., words[j][0] - words[j-1][1])
            left = words[j-1][2].rstrip().rstrip(CLOSERS)
            right = words[j][2].strip().casefold()
            clause = left.endswith((";", ":", ",", "—", "–"))
            joiner = right.strip("¿¡,") in {"pero", "aunque", "porque", "entonces", "mientras", "sino"}
            locked = bool(ABBR.search(left) or INITIALS.search(left) or
                          (DECIMAL.search(left) and right[:1].isdigit()) or
                          not WORD.search(right))
            score = (3.5 * min(gap, 1.) + 1.2 * clause + .35 * joiner
                   - .13 * abs(length - 8.0) - (2.5 if length < 3 or remain < 2 else 0)
                   - (6 if locked else 0))
            options.append((score, j))
        j = max(options)[1]
        yield i, j
        i = j

def sentence_groups(segments):
    out, pending = [], []
    def emit(text, a, b, part_words=None):
        if text and math.isfinite(a) and math.isfinite(b) and b > a >= 0:
            item = {"text":text,"start":a,"end":b}
            if part_words is not None:
                item["words"] = [{"start": w[0], "end": w[1], "text": w[2]} for w in part_words]
            out.append(item)
    def flush():
        if not pending:
            return
        for lo, hi in ranges(pending):
            part = pending[lo:hi]
            emit(spelling(part), part[0][0], max(w[1] for w in part), part)
        pending.clear()
    # Preserve ASR order. No fabricated word timestamps in fallback segments.
    stream = []
    for s in segments:
        words = getattr(s, "words", None) or []
        valid = []
        for w in words:
            try:
                a, b, tok = float(w.start), float(w.end), w.word
            except (AttributeError, TypeError, ValueError):
                continue
            if math.isfinite(a) and math.isfinite(b) and 0 <= a <= b and tok.strip():
                valid.append((a, b, tok))
        if valid and len(valid) == sum(bool(w.word.strip()) for w in words):
            stream.extend(("word", w) for w in valid)
        elif s.text.strip():
            stream.append(("phrase", (float(s.start), float(s.end), s.text.strip())))
    for i, (kind, w) in enumerate(stream):
        if kind == "phrase":
            flush()
            emit(w[2], max(w[0], out[-1]["start"] if out else 0), w[1])
            continue
        pending.append(w)
        # Avoid quadratic joins on long unpunctuated speech.
        tail = spelling(pending[-4:])
        next_kind, nxt = stream[i+1] if i+1 < len(stream) else (None, None)
        gap = nxt[0] - w[1] if nxt else 0
        if next_kind == "word" and not WORD.search(nxt[2]) and nxt[2].strip()[:1] in CLOSERS:
            continue
        if end_of_sentence(tail, nxt[2] if next_kind == "word" else "", gap):
            flush()
    flush()
    return out

def self_test():
    from types import SimpleNamespace as S
    def s(a,b,t,ws):
        return S(start=a,end=b,text=t,words=[S(start=x,end=y,word=z) for x,y,z in ws])
    def g(ws):
        return sentence_groups([s(0,100,"",ws)])
    for phrase in [
        [(0,.4," El"),(.4,.9," Sr."),(.9,1.5," Pérez"),(1.5,2.1," llegó.")],
        [(0,.5," Cuesta"),(.5,.7," 3."),(.7,.9,"14"),(.9,1.4," pesos.")],
        [(0,.4," La"),(.4,.7," Dra."),(.7,1.0," García"),(1.,1.8," llegó.")],
    ]:
        assert len(g(phrase)) == 1, g(phrase)
    for phrase in [
        [(0,.5," «Hola.»"),(.8,1.4," Seguimos.")],
        [(0,.5," «Hola."),(.5,.5,"»"),(.8,1.4," Seguimos.")],
        [(0,.5," ¿Cómo estás?"),(.8,1.4," ¡Bien!")],
    ]:
        assert len(g(phrase)) == 2, g(phrase)
    mixed = sentence_groups([s(0,1," Hola",[(0,1," Hola")]),s(1,2," Buenos días.",[])])
    assert [x["text"] for x in mixed] == ["Hola","Buenos días."] and mixed[1]["start"] == 1
    words = [(j*.5, j*.5+.36, " palabra" + ("," if j%15==14 else "")) for j in range(74)]
    got = g(words)
    assert len(got)>1 and max(x["end"]-x["start"] for x in got)<=SOFT
    assert " ".join(x["text"] for x in got)==spelling(words)
    print("8 synthetic checks passed")

def main():
    if sys.argv[1:] == ["--self-test"]:
        self_test()
        return 0
    args = v1.parse_args()
    if not args.output or args.output.expanduser().exists():
        print("Pass --output with a new directory; existing result sets are protected.", file=sys.stderr)
        return 2
    if not math.isfinite(args.padding) or not 0 <= args.padding <= .5:
        print("--padding must be between 0 and 0.5 seconds.", file=sys.stderr)
        return 2
    v1.sentence_groups = sentence_groups
    return v1.main()

if __name__ == "__main__":
    raise SystemExit(main())
