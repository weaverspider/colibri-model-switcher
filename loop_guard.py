"""Anti-loop e parametri per il server di Colibri. Non fa parte di Colibri:
lo installa Colibri Modelli (github.com/weaverspider/colibri-model-switcher).

1. LoopGuard ferma la generazione quando la fine del testo e' diventata ciclica.
2. clean_messages toglie le ripetizioni dalla cronologia prima che il modello la rilegga.

3. apply_request applica a ogni messaggio i valori di parametri.json, scritto da
   Colibri Modelli: valgono subito, senza riavviare il server.

COLI_LOOP_GUARD=0 disattiva il controllo dei loop.
"""
import json
import os
import re
import sys

NOTICE = "\n\n[Risposta interrotta: il modello aveva iniziato a ripetersi]"
TAIL = 8000        # caratteri finali esaminati
STEP = 80          # nuovi caratteri fra un controllo e l'altro
PROBE = 24

PARAMS_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "parametri.json")
DEFAULTS = {
    "temperatura": None,        # None: quella scelta nella chat
    "top_p": None,              # None: 0,9 di Colibri
    "max_token": None,          # None: quello della chat
    "ragionamento": "chat",     # chat | spento
    "messaggi_cronologia": 0,   # 0: tutti
    "blocco_loop": True,
    "sensibilita": "media",     # bassa | media | alta
    "riprese": 1,               # quante volte riprendere dopo un loop
    "aumento_temperatura": 0.3,
}
LEVELS = {"bassa": (800, 8, 5), "media": (400, 5, 3), "alta": (250, 4, 3)}
_cache = (None, dict(DEFAULTS))


def _number(value, low, high, whole=False):
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not low <= value <= high:
        return None
    return int(value) if whole else float(value)


def check_params(raw):
    """I valori validi del file; quelli errati tornano al predefinito."""
    p = dict(DEFAULTS)
    if not isinstance(raw, dict):
        return p
    p["temperatura"] = _number(raw.get("temperatura"), 0, 2)
    p["top_p"] = _number(raw.get("top_p"), 0.05, 1)
    p["max_token"] = _number(raw.get("max_token"), 16, 131072, True)
    for key, low, high, whole in (("messaggi_cronologia", 0, 1000, True), ("riprese", 0, 5, True),
                                  ("aumento_temperatura", 0, 1, False)):
        value = _number(raw.get(key), low, high, whole)
        if value is not None:
            p[key] = value
    if raw.get("ragionamento") in ("chat", "spento"):
        p["ragionamento"] = raw["ragionamento"]
    if raw.get("sensibilita") in LEVELS:
        p["sensibilita"] = raw["sensibilita"]
    if isinstance(raw.get("blocco_loop"), bool):
        p["blocco_loop"] = raw["blocco_loop"]
    return p


def params():
    global _cache
    try:
        stat = os.stat(PARAMS_FILE)
        stamp = (stat.st_mtime_ns, stat.st_size)
        if _cache[0] != stamp:
            with open(PARAMS_FILE, encoding="utf-8") as handle:
                _cache = (stamp, check_params(json.load(handle)))
    except FileNotFoundError:
        _cache = (None, dict(DEFAULTS))
    except (OSError, ValueError):
        pass                                      # file a meta': restano i valori di prima
    return _cache[1]


def apply_request(body):
    """I parametri della finestra su una richiesta di chat. Gli agenti (con strumenti) restano com'erano."""
    if not isinstance(body, dict) or body.get("tools") or body.get("functions"):
        return body
    p, body = params(), dict(body)
    if p["temperatura"] is not None:
        body["temperature"] = p["temperatura"]
    if p["top_p"] is not None:
        body["top_p"] = p["top_p"]
    if p["max_token"] is not None:
        key = "max_tokens" if body.get("max_completion_tokens") is None and body.get("max_tokens") else "max_completion_tokens"
        asked = body.get(key)
        body[key] = min(asked, p["max_token"]) if type(asked) is int and asked > 0 else p["max_token"]
    if p["ragionamento"] == "spento":
        body["enable_thinking"] = False
        body.pop("reasoning_effort", None)
    keep, messages = p["messaggi_cronologia"], body.get("messages")
    if keep and isinstance(messages, list) and all(isinstance(m, dict) for m in messages):
        lead = 0
        while lead < len(messages) and messages[lead].get("role") in ("system", "developer"):
            lead += 1
        start = max(lead, len(messages) - keep)
        while start > lead and start < len(messages) - 1 and messages[start].get("role") != "user":
            start += 1                            # si riparte sempre da una domanda
        if start > lead:
            body["messages"] = messages[:lead] + messages[start:]
    return body


def joined_stats(first, second):
    """Le statistiche di una risposta generata in due riprese."""
    parts = (first, second)
    tokens = sum(part["completion_tokens"] for part in parts)
    seconds = sum(part["completion_tokens"] / part["tokens_per_second"] for part in parts
                  if part.get("tokens_per_second"))
    return dict(second, prompt_tokens=first["prompt_tokens"], completion_tokens=tokens,
                tokens_per_second=tokens / seconds if seconds else 0.0)


def enabled():
    return params()["blocco_loop"] and os.environ.get("COLI_LOOP_GUARD", "1").strip().lower() not in ("0", "off", "false", "no")


def _is_loop(unit, span):
    period = len(unit)
    least, short, long = LEVELS[params()["sensibilita"]]
    if not any(ch.isalnum() for ch in unit):
        return span >= 1000                       # righe di trattini, spazi, bordi di tabelle
    if period >= 200:
        return span >= long * period
    return span >= max(least, short * period)


def _periodic(text):
    """(lunghezza da conservare fino alla prima copia compresa, periodo), o None."""
    base = max(0, len(text) - TAIL)
    s = text[base:]
    n = len(s)
    if n < LEVELS[params()["sensibilita"]][0]:
        return None
    probe = s[-PROBE:]
    at = n - PROBE
    for _ in range(40):
        at = s.rfind(probe, 0, at + PROBE - 1)
        if at < 0:
            return None
        period = n - PROBE - at
        if period * 3 > n:
            return None
        i = n - 1
        while i >= period and s[i] == s[i - period]:
            i -= 1
        start = i - period + 1                    # primo carattere della zona ciclica
        if _is_loop(s[-period:], n - start):
            return base + start + period, period
    return None


def _same_lines(text):
    """Poche righe lunghe che si alternano, anche se cambia solo il numero dell'elenco."""
    base = max(0, len(text) - TAIL)
    rows, pos = [], base
    for line in text[base:].splitlines(True):
        body = line.strip()
        if len(body) >= 40:
            rows.append((pos + len(line), body))
        pos += len(line)
    same = lambda b: re.sub(r"\d+", "0", b)
    for normalise, most, count in ((same, 1, 10), (lambda b: b, 4, 24), (same, 2, 24)):
        if len(rows) < count:
            continue
        keys = [normalise(body) for _, body in rows]
        wanted = set(keys[-count:])
        if len(wanted) > most:
            continue
        first = len(keys) - count
        while first > 0 and keys[first - 1] in wanted:
            first -= 1
        seen = set()
        for (end, _), key in zip(rows[first:], keys[first:]):
            seen.add(key)
            if seen == wanted:
                return end
    return None


def find_loop(text):
    found = _periodic(text)
    return _same_lines(text) if found is None else found[0]


class LoopGuard:
    def __init__(self, on_text, stopped=None, notice=True):
        self.on_text = on_text
        self.inner_stopped = stopped
        self.notice = notice
        self.text = ""
        self.fresh = 0
        self.total = 0
        self.tripped = False
        self.full = ""
        self.resumed = 0
        self.retries = params()["riprese"]

    def resume(self):
        """Il testo da cui riprendere dopo un loop, o None se la risposta deve finire qui."""
        if not self.tripped or not self.retries or (self.inner_stopped and self.inner_stopped()):
            return None
        self.retries -= 1
        self.resumed += 1
        clean = _collapse(self.full)
        clean = clean[:max(len(clean) // 2, len(clean) - 500 * self.resumed)]   # piu' indietro a ogni tentativo
        cut = clean.rfind("\n", max(0, len(clean) - 600))
        if cut < 0:
            cut = clean.rfind(". ", max(0, len(clean) - 600))
        clean = (clean[:cut + 1] if cut > 0 else clean).rstrip() + "\n"
        sys.stderr.write(f"[loop-guard] loop dopo {self.total} caratteri: riprendo la risposta\n")
        self.full, self.text, self.fresh, self.tripped = clean, clean[-TAIL:], 0, False
        self.on_text("\n\n")
        return clean

    def feed(self, chunk):
        if self.tripped:
            return None
        self.full += chunk
        self.text = (self.text + chunk)[-TAIL:]
        self.fresh += len(chunk)
        self.total += len(chunk)
        if self.fresh >= STEP:
            self.fresh = 0
            self.tripped = find_loop(self.text) is not None
        return self.on_text(chunk)

    def stopped(self):
        return self.tripped or bool(self.inner_stopped and self.inner_stopped())

    def finish(self):
        if not self.tripped:
            return
        sys.stderr.write(f"[loop-guard] risposta ripetitiva fermata dopo {self.total} caratteri\n")
        if self.notice and not (self.inner_stopped and self.inner_stopped()):
            self.on_text(NOTICE)


def _collapse(text):
    """Il testo con una sola copia di ogni zona ciclica, anche se il loop e' nel mezzo."""
    source = text.replace(NOTICE, "")
    out, cut, at = "", False, 0
    while at < len(source):
        out += source[at:at + STEP]
        at += STEP
        found = _periodic(out)
        keep = _same_lines(out) if found is None else found[0]
        if keep is not None:
            out, cut = out[:keep], True
            while found and at < len(source) and source[at] == source[at - found[1]]:
                at += 1                           # il resto dello stesso ciclo
    return out.rstrip() if cut or source != text else text


def clean_messages(messages):
    """Copia della conversazione senza loop e senza risposte lunghe identiche fra loro."""
    if not enabled() or not all(isinstance(m, dict) for m in messages):
        return messages
    out, seen, pending, changed = [], set(), None, 0
    last = len(messages) - 1
    for index, message in enumerate(messages):
        content = message.get("content")
        plain = isinstance(content, str)
        if message.get("role") == "assistant" and plain and index != last and not message.get("tool_calls"):
            clean = _collapse(content)
            if clean != content:
                message = dict(message, content=clean)
                changed += 1
            key = " ".join(clean.split())
            follows = messages[index + 1]
            if (len(key) >= 200 and key in seen and out and out[-1].get("role") == "user"
                    and isinstance(out[-1].get("content"), str)
                    and follows.get("role") == "user" and isinstance(follows.get("content"), str)):
                pending = out.pop()["content"]    # la domanda resta, unita alla successiva
                changed += 1
                continue
            seen.add(key)
        elif pending is not None:
            message = dict(message, content=pending + "\n\n" + content)
            pending = None
        out.append(message)
    if changed:
        sys.stderr.write(f"[loop-guard] cronologia: {changed} ripetizioni tolte\n")
    return out if changed else messages
