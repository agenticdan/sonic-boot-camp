-- =============================================================================
-- Guile Charge Coach  (REFramework / Street Fighter 6)
-- Mostra o charge do Guile lido direto do jogo, avisa com som quando carrega
-- e explica por que um especial nao saiu ou por que o combo caiu.
--
-- Funciona so em: Treino, Guia de personagem / Trials e Replay.
-- Fica desligado em qualquer modo online.
-- So LE dados do jogo e toca um som: nao aperta botao nem altera nada da luta.
-- =============================================================================

local VERSION     = "1.7"
local CONFIG_FILE = "guile_coach_config.json"
local LOG_FILE    = "guile_coach_log.json"
local DIAG_FILE   = "guile_coach_diag.json"
local TRACE_FILE  = "guile_coach_trace.json"
local TRACE_OLD_FILE = "guile_coach_trace_anterior.json"
local GUILE_ID    = 18

-- ---------------------------------------------------------------------------
-- Configuracao
-- ---------------------------------------------------------------------------
local DEFAULTS = {
    config_version = 5,
    enabled      = true,
    window       = true,   -- janela propria de opcoes
    side         = 1,      -- 1 = automatico, 2 = P1, 3 = P2
    show_bars    = true,
    show_super   = false,
    show_cards   = true,
    show_success = true,
    keep_cards   = true,   -- as explicacoes ficam ate reiniciar o treino
    card_seconds = 9,      -- usado so quando keep_cards esta desligado
    max_cards    = 2,
    x            = 0.5,
    y            = 0.19,
    scale        = 1.0,
    screen_h     = 0,      -- altura da tela vista por ultimo (define o tamanho da fonte)
    no_accents   = false,
    sound        = true,
    sound_source = 1,      -- 1 = som do jogo, 2 = programa a parte
    sfx_boom     = 18203,
    sfx_fk       = 18212,
    sfx_number   = 122,    -- numero na lista "Ouvir todos os sons"; vira o efeito certo no primeiro uso
    sound_boom   = true,
    sound_fk     = true,
    sound_combo  = false,  -- apitar so durante combo
    lead         = 0,      -- avisar N frames antes de completar
}

local cfg = {}
do
    local ok, saved = pcall(json.load_file, CONFIG_FILE)
    saved = (ok and type(saved) == "table") and saved or {}
    if saved.config_version ~= DEFAULTS.config_version then saved.sfx_number, saved.config_version = nil, nil end
    for k, v in pairs(DEFAULTS) do
        if type(saved[k]) == type(v) then cfg[k] = saved[k] else cfg[k] = v end
    end
end
local cfg_dirty_at
local function save_cfg() pcall(json.dump_file, CONFIG_FILE, cfg) end

-- ---------------------------------------------------------------------------
-- Erros e diagnostico (gravados em reframework/data para facilitar o ajuste)
-- ---------------------------------------------------------------------------
local diag = { version = VERSION, errors = {}, charges = {}, sound = {}, mode = 0 }
local diag_seen, diag_dirty = {}, true
local function note_error(where, err)
    local msg = where .. ": " .. tostring(err)
    if diag_seen[msg] or #diag.errors >= 20 then return end
    diag_seen[msg] = true
    diag.errors[#diag.errors + 1] = msg
    diag_dirty = true
    pcall(function() log.warn("[GuileCoach] " .. msg) end)
end
local function flush_diag()
    if diag_dirty then diag_dirty = false; pcall(json.dump_file, DIAG_FILE, diag) end
end

-- ---------------------------------------------------------------------------
-- Golpes do Guile (action id -> nome)
-- ---------------------------------------------------------------------------
local NAMES = {
    [600]="5LP",[601]="5LP",[602]="5LP",[605]="5MP",[607]="4HP (TC)",[609]="5HP",
    [612]="5LK",[615]="5MK",[618]="5HK",[621]="2LP",[623]="2LP",[624]="2LP",
    [625]="2MP",[626]="2MP",[627]="2MP (TC)",[629]="2HP",[632]="2LK",[634]="2LK",
    [635]="2LK",[637]="2MK",[639]="6MP (TC)",[641]="2HK",[645]="jLP",[646]="jMP",
    [647]="jHP",[648]="jLK",[649]="jMK",[650]="jHK",[653]="3HK",[654]="3HK (TC)",
    [656]="4HP",[659]="4LK",[662]="4MK",[665]="6MP",[668]="6HP",[671]="6MK",
    [672]="6MK",[674]="6HK",[730]="Drive Rush (cancel)",[731]="Drive Rush",
}
local function in_range(x, a, b) return x >= a and x <= b end
local function is_boom(a)   return in_range(a, 898, 906) end
local function is_blade(a)  return in_range(a, 918, 921) end
local function is_cross(a)  return in_range(a, 930, 953) end
local function is_fk(a)     return in_range(a, 980, 999) end
local function is_sa1(a)    return in_range(a, 1200, 1202) end
local function is_sa2(a)    return in_range(a, 1210, 1229) end
local function is_sa3(a)    return in_range(a, 1240, 1249) end
local function is_normal(a) return in_range(a, 600, 674) and a ~= 651 end
local function is_air(a)    return in_range(a, 33, 38) or in_range(a, 645, 650) end
local function is_special(a)
    return is_boom(a) or is_blade(a) or is_cross(a) or is_fk(a) or is_sa1(a) or is_sa2(a) or is_sa3(a)
end
local function is_attack(a)
    return is_normal(a) or is_special(a) or in_range(a, 700, 703) or in_range(a, 850, 857)
end
local function move_name(a)
    if NAMES[a] then return NAMES[a] end
    if a == 906 or a == 898 then return "Sonic Boom OD" end
    if is_boom(a)  then return "Sonic Boom" end
    if is_blade(a) then return "Sonic Blade" end
    if is_cross(a) then return "Sonic Cross" end
    if is_fk(a)    then return "Flash Kick" end
    if is_sa1(a)   then return "SA1" end
    if is_sa2(a)   then return a <= 1211 and "SA2" or "Sonic Break" end
    if is_sa3(a)   then return "SA3" end
    if in_range(a, 700, 725) then return "agarrão" end
    if in_range(a, 850, 857) then return "Drive Impact" end
    return "golpe " .. tostring(a)
end

-- ---------------------------------------------------------------------------
-- NUCLEO: recebe um quadro por vez e gera os avisos. Nao toca no jogo.
-- ---------------------------------------------------------------------------
local P_MASK, K_MASK = 16 | 32 | 64, 128 | 256 | 512
local HIST = 200

local core = {}
local function new_charge(back)
    return { back = back, cur = 0, ok = 45, max = back and 10 or 12, seg = 0, zero = 0, full = nil, rel = nil, spent = 0, rels = {} }
end
local events = {}       -- avisos (mais novo primeiro)
local log_dirty         -- hora do ultimo aviso ainda nao gravado
local on_ready          -- funcao chamada quando um charge completa
local read_main, count_shots   -- leituras feitas so quando preciso
local once                     -- caixa-preta

local function reset_core()
    core = {
        i = 0, hist = {}, acts = {}, prev = nil,
        sb = new_charge(true), fk = new_charge(false), sa = new_charge(true),
        pend = nil, last_fail = nil, last_rel = {}, combo = nil, drop = nil,
        last_contact = -999, flash = {},
    }
end
reset_core()

local function H(i) return core.hist[i % HIST] end
local function valid(i) local h = H(i); return h and h.i == i and h or nil end

local function push_event(ev)
    ev.i, ev.clock = core.i, os.clock()
    -- caixa-preta: os ultimos quadros, para analise posterior
    local t = {}
    for q = math.max(1, core.i - 110), core.i do
        local h = valid(q)
        if h then
            t[#t + 1] = string.format("%d|%s|%d|%d/%d|%d|%d|%d|%d|%d", q, h.d, h.btn >> 4, h.act, h.af, h.sb, h.fk, h.cc, h.ohs, h.hs)
        end
    end
    ev.frames = t
    table.insert(events, 1, ev)
    while #events > 40 do table.remove(events) end
    log_dirty = os.clock()
    return ev
end

local function plural(n) return tostring(n) .. "f" end

-- Atualiza um contador de charge e guarda como ele foi solto
local function track_charge(c, cur, ok, max, consumed)
    local i, prev = core.i, c.cur
    c.ok, c.max = ok or c.ok, max or c.max
    if cur < prev and prev > 0 then
        c.rel = {
            i = i, val = prev, seg = c.seg, consumed = consumed,
            spare = c.full and (i - c.full) or 0, before = c.rel, zero = c.zero,
        }
        c.rel.before = c.rel.before and {
            i = c.rel.before.i, val = c.rel.before.val, consumed = c.rel.before.consumed,
        } or nil
        c.zero, c.full = i, nil
        table.insert(c.rels, 1, { i = i, val = prev, consumed = consumed })
        c.rels[6] = nil
    end
    if cur > 0 and (prev == 0 or cur < prev) then c.seg = i - cur + 1 end
    if consumed then c.spent = i; c.zero = i end
    if cur >= c.ok and not c.full then c.full = i end
    local lead = math.max(0, math.min(20, cfg.lead or 0))
    if cur >= c.ok - lead and prev < c.ok - lead then c.just_ready = true else c.just_ready = false end
    c.cur = cur
end

-- Quadros restantes para apertar o botao depois de soltar (0 = fechada)
local function window_left(c)
    local r = c.rel
    if not r or r.consumed or r.val < c.ok or c.spent >= r.i then return 0 end
    return math.max(0, c.max - (core.i - r.i + 1) + 1)
end

local function last_action(pred, before)
    for n = #core.acts, 1, -1 do
        local a = core.acts[n]
        if a.start <= before and pred(a.id) then return a end
    end
end

-- Explica por que faltou charge
local function explain_short(c, rel, what, dir)
    local miss = c.ok - rel.val
    local out = { string.format("Charge: %d de %df. Faltaram %s.", rel.val, c.ok, plural(miss)) }
    local b = rel.before
    local sp = last_action(is_special, rel.seg)
    if b and not b.consumed and b.val >= 8 and b.val < c.ok and rel.seg - b.i <= 15
        and not (sp and sp.start >= b.i) then
        out[2] = string.format("O charge zerou no meio: você soltou %s por %s quando já tinha %s.",
            dir, plural(math.max(1, rel.seg - b.i)), plural(b.val))
    elseif sp and rel.seg - sp.start <= 70 then
        local idle = math.max(0, rel.seg - sp.start - 1)
        if idle >= miss then
            out[2] = string.format("Depois do %s você levou %s para voltar a segurar %s. Volte %s antes.",
                move_name(sp.id), plural(idle), dir, plural(miss))
        elseif idle > 0 then
            out[2] = string.format("Depois do %s você levou %s para voltar a segurar %s. Mesmo voltando na hora faltariam %s: atrase o %s ou use mais um golpe antes.",
                move_name(sp.id), plural(idle), dir, plural(miss - idle), what)
        else
            out[2] = string.format("Você voltou a segurar na hora certa. Falta tempo: atrase o %s %s ou use mais um golpe antes.", what, plural(miss))
        end
    else
        out[2] = string.format("Segure %s por mais %s antes de soltar.", dir, plural(miss))
    end
    return out, miss
end

local function fail_event(p, kind, lines)
    local got = p.got and move_name(p.got) or nil
    if got then lines[#lines + 1] = "No lugar saiu: " .. got .. "." end
    local ev = push_event({ type = "falha", kind = kind, what = p.what, title = string.upper(p.what) .. " NÃO SAIU", lines = lines, color = "bad" })
    core.last_fail = { i = p.i, ev = ev, what = p.what }
    core.last_rel[p.kind] = p.rel and p.rel.i or nil
end

local function resolve_fail(p)
    local c, rel = p.c, p.rel
    if p.kind == "SA" then
        local need = p.need
        if p.super < need then
            return fail_event(p, "sem_barra", { string.format("Faltou barra: o %s pede %d e você tinha %.1f.", p.what, need // 10000, p.super // 1000 / 10) })
        elseif rel.val < c.ok then
            local lines = explain_short(c, rel, p.what, "trás")
            return fail_event(p, "charge", lines)
        elseif p.since > c.max then
            return fail_event(p, "lento", {
                string.format("Movimento lento: %s entre soltar o charge e apertar.", plural(p.since)),
                string.format("A janela é de cerca de %s. Faça frente, trás, frente mais rápido.", plural(c.max)) })
        end
        return fail_event(p, "ocupado", { "Charge e tempo estavam certos.", "O golpe anterior não podia ser cancelado nesse momento." })
    end

    local boom = p.kind == "SB"
    local dir, go, btn = boom and "trás" or "baixo", boom and "frente" or "cima", boom and "soco" or "chute"
    if p.early then
        return fail_event(p, "botao_antes", {
            string.format("Você apertou o %s %s antes de ir para %s.", btn, plural(p.early), go),
            string.format("Primeiro %s, depois o %s (ou os dois juntos).", go, btn) })
    end
    if rel.val < c.ok then
        local lines = explain_short(c, rel, p.what, dir)
        return fail_event(p, "charge", lines)
    end
    if boom and p.d == "3" and p.since <= c.max then
        return fail_event(p, "diagonal", {
            string.format("O charge estava cheio e o soco entrou a tempo (%s de %df).", plural(p.since), c.max),
            "Mas baixo ainda estava segurado (3). Solte baixo e vá para frente pura (6) antes do soco." })
    end
    if p.since > c.max then
        return fail_event(p, "janela", {
            string.format("O charge estava cheio, mas passaram %s entre soltar e apertar.", plural(p.since)),
            string.format("A janela é de %s. Aperte o %s junto com %s.", plural(c.max), btn, go) })
    end
    if boom and (p.shots or 0) > 0 then
        return fail_event(p, "projetil", { "Comando certo, mas já havia um projétil seu na tela.", "O limite é um Sonic Boom por vez." })
    end
    local pa = p.during
    if pa and is_normal(pa) then
        if p.contact and p.contact >= 0 then
            return fail_event(p, "cancel", {
                "Charge e comando estavam certos.",
                string.format("O %s não cancelou: o %s entrou %s depois do contato. Aperte mais perto do impacto.", move_name(pa), btn, plural(p.contact)) })
        end
        return fail_event(p, "sem_contato", {
            "Charge e comando estavam certos.",
            string.format("O %s não encostou, e sem contato ele não cancela.", move_name(pa)) })
    end
    return fail_event(p, "ocupado", {
        "Charge e comando estavam certos.",
        pa and is_attack(pa) and string.format("O Guile ainda estava preso no %s quando você apertou.", move_name(pa))
            or "O Guile ainda não podia agir quando você apertou." })
end

local function resolve_ok(p, act)
    core.last_fail = nil
    if not cfg.show_success then return end
    local boom, od = p.kind == "SB", act == 906 or act == 898 or act == 986 or act == 995
    local lines, perfect = {}, nil
    if p.kind ~= "SA" and not od then
        perfect = (boom and act % 2 == 1 and act >= 901) or
                  (not boom and (act == 981 or act == 983 or act == 985 or act == 990 or act == 992 or act == 994))
    end
    if p.rel and p.rel.val >= p.c.ok then
        lines[1] = p.rel.spare <= 0 and "Charge no limite: sem folga." or string.format("Charge pronto %s antes de soltar.", plural(p.rel.spare))
    end
    if perfect == false and p.gap then
        lines[#lines + 1] = string.format("Não foi o perfeito: %s entre %s e o %s. Tente até 2f.", plural(p.gap), boom and "frente" or "cima", boom and "soco" or "chute")
    end
    push_event({ type = "ok", kind = perfect and "perfeito" or "normal", what = p.what,
        title = p.what .. (perfect and " PERFEITO" or " saiu"), lines = lines, color = perfect and "good" or "info", brief = true })
end

-- soco+chute da mesma forca = agarrao, parry/Drive Rush ou Drive Impact
local function is_pair(btn)
    return (btn & 144) == 144 or (btn & 288) == 288 or (btn & 576) == 576
end

-- Ha quantos quadros a direcao esta segurada (bit = campo do historico)
local function held_since(field)
    local q = core.i
    if not H(q)[field] then return nil end
    while valid(q - 1) and H(q - 1)[field] do q = q - 1 end
    return q
end

local function try_open_attempt(f, newP, newK)
    local i = core.i
    if is_pair(f.btn) or (f.my_stun or 0) > 0 then return end
    if is_blade(f.act) or is_cross(f.act) or is_sa2(f.act) or is_sa1(f.act) or is_sa3(f.act) then return end
    if is_air(f.act) and not newK then return end

    local base = { i = i, d = f.d, during = f.act, live = 0, super = f.super }
    base.quiet = in_range(f.act, 700, 725)     -- apertar botoes durante o agarrao nao e tentativa
    base.contact = (core.last_contact > 0 and valid(core.last_contact) and core.acts[#core.acts]
        and core.last_contact >= core.acts[#core.acts].start) and (i - core.last_contact) or nil

    -- Super: carrega, frente, tras, frente + botao
    local rel = core.sb_big
    if rel and i - rel.i <= 40 and core.last_rel.SA ~= rel.i then
        local function back_to(q, field)      -- inicio do trecho 'field' que termina perto de q
            local stop = q - 8
            while valid(q) and not H(q)[field] do q = q - 1; if q < stop then return nil end end
            if not valid(q) then return nil end
            local last = q
            while valid(q - 1) and H(q - 1)[field] do q = q - 1 end
            return q, last
        end
        local f2 = back_to(i, "fwd")
        local b2 = f2 and back_to(f2 - 1, "back")
        local f1 = b2 and back_to(b2 - 1, "fwd")
        if f1 and f1 >= rel.i - 1 and f1 - rel.i <= 10 and f2 - b2 <= 14 and b2 - f1 <= 14 then
            base.kind, base.c, base.rel, base.since = "SA", core.sa, rel, i - rel.i + 1
            base.what, base.need = newP and "SA1" or "SA3", newP and 10000 or 30000
            return base
        end
    end

    local function open(kind, c, what, field)
        local rel, since = c.rel, held_since(field)
        base.kind, base.c, base.what = kind, c, what
        if since and rel and not rel.consumed and rel.val >= 25 and i - since <= 7
            and since >= rel.i - 1 and i - rel.i <= 20 and core.last_rel[kind] ~= rel.i then
            base.rel, base.gap, base.since = rel, i - since, i - rel.i + 1
            if c.spent > rel.i and c.spent < i then return nil end
            return base
        end
        -- botao antes da direcao: espera ate 3f para ver se a direcao vem
        if not since and ((c.cur >= c.ok) or (rel and not rel.consumed and rel.val >= c.ok and i - rel.i + 1 <= c.max and c.spent < rel.i)) then
            base.wait, base.field, base.rel = 3, field, rel
            return base
        end
    end
    if newP then return open("SB", core.sb, "Sonic Boom", "fwd") end
    if newK then return open("FK", core.fk, "Flash Kick", "up") end
end

local function wanted(p, act)
    if p.kind == "SB" then return is_boom(act) end
    if p.kind == "FK" then return is_fk(act) end
    return is_sa1(act) or is_sa3(act)
end

local function step_attempts(f, changed)
    local i, p = core.i, core.pend
    local pr = core.prev
    local newP = (f.btn & P_MASK) & ~(pr and pr.btn or 0)
    local newK = (f.btn & K_MASK) & ~(pr and pr.btn or 0)

    if p then
        if changed and wanted(p, f.act) then
            core.pend = nil
            if not p.wait then resolve_ok(p, f.act) end
            p = nil
        elseif p.wait then
            if f[p.field] then
                local c = p.c
                p.early, p.wait = i - p.i, nil
                p.rel = (c.rel and c.rel.i >= p.i - 4) and c.rel or p.rel
                p.since = p.rel and (i - p.rel.i + 1) or 1
            else
                p.wait = p.wait - 1
                if p.wait <= 0 then core.pend, p = nil, nil end
            end
        end
    end
    if p and i - p.i <= 3 and is_pair(f.btn) then core.pend, p = nil, nil end
    if p and not p.wait then
        if changed and i >= p.i and (is_attack(f.act) or is_air(f.act)) and not p.got then p.got, p.got_i = f.act, i end
        if f.hs == 0 then p.live = p.live + 1 end
        if (p.got and i - p.got_i >= 5) or p.live > 16 or i - p.i > 60 then
            core.pend = nil
            if not (p.quiet or (p.got and is_sa2(p.got))) then resolve_fail(p) end
            p = nil
        end
    end
    if newP ~= 0 or newK ~= 0 then
        local n = try_open_attempt(f, newP ~= 0, newK ~= 0)
        if n and (not p or p.wait or not n.wait) then
            if n.kind == "SB" and count_shots then n.shots = count_shots() end
            core.pend = n
            if changed and wanted(n, f.act) then
                core.pend = nil
                if not n.wait then resolve_ok(n, f.act) end
            elseif changed and is_attack(f.act) then
                n.got, n.got_i = f.act, i
            end
        end
    end
end

-- Combo que caiu por tempo (o oponente se recuperou em pe / agachado)
local function seq_text(list, before)
    local t = {}
    for _, m in ipairs(list) do if m.start < before then t[#t + 1] = m.name end end
    local extra = #t > 6
    while #t > 6 do table.remove(t, 1) end
    return (extra and "... > " or "") .. table.concat(t, " > ")
end

local DIR_NAMES = { ["1"]="baixo-trás (1)", ["2"]="baixo (2)", ["3"]="baixo-frente (3)", ["4"]="trás (4)", ["5"]="neutro (5)",
    ["6"]="frente (6)", ["7"]="cima-trás (7)", ["8"]="cima (8)", ["9"]="cima-frente (9)" }
local function open_drop()
    local c = core.combo
    core.drop = { r = core.i, seq = c and c.seq or {}, last_hit = c and c.last_hit or core.i }
end

local function free_frame(a)       -- primeiro quadro em que o golpe 'a' libera o Guile
    return a.free or a.finish or core.i
end

local function step_drop(f)
    local d, i = core.drop, core.i
    if not d then return end
    local lf = core.last_fail
    if lf and lf.i >= d.last_hit - 25 and not lf.ev.merged then
        lf.ev.merged = true
        lf.ev.title = "COMBO CAIU: " .. seq_text(d.seq, lf.i) .. " > (" .. lf.what .. ")"
        table.insert(lf.ev.lines, 1, "O " .. lf.what .. " não saiu.")
        lf.ev.wrap, lf.ev.clock = nil, os.clock()
        log_dirty = os.clock()
        core.drop = nil
        return
    end
    if core.pend then return end

    -- Achou contato: mede o atraso
    if core.last_contact >= d.r then
        core.drop = nil
        local late = core.last_contact - d.r + 1
        local cur, idx
        for n = #core.acts, 1, -1 do
            local a = core.acts[n]
            if is_attack(a.id) and a.start <= core.last_contact then cur, idx = a, n; break end
        end
        if not cur or cur.start < d.last_hit or cur.start > d.r + 6 or late > 12 then return end
        local before
        for n = idx - 1, 1, -1 do if is_attack(core.acts[n].id) then before = core.acts[n]; break end end
        local lines = { string.format("O %s encostou %s tarde.", move_name(cur.id), plural(late)) }
        if is_boom(cur.id) and not (before and is_normal(before.id) and cur.start - d.last_hit <= 30) then return end
        if before then
            local delay = math.max(0, cur.start - free_frame(before))
            if is_boom(cur.id) then
                lines[2] = string.format("Ele começou %s depois que o %s liberou. O Boom viaja: chegue mais perto ou cancele antes.", plural(delay), move_name(before.id))
            elseif delay >= late then
                lines[2] = string.format("Você esperou %s depois que o %s acabou. Aperte %s antes.", plural(delay), move_name(before.id), plural(late))
            elseif delay > 0 then
                lines[2] = string.format("Você esperou %s, mas mesmo no tempo perfeito faltariam %s: esse link pede counter hit, Drive Rush ou um golpe mais rápido.", plural(delay), plural(late - delay))
            else
                lines[2] = "Você apertou no tempo certo. Esse link pede counter hit, Drive Rush ou um golpe mais rápido."
            end
        end
        push_event({ type = "caiu", kind = "tarde", title = "COMBO CAIU: " .. seq_text(d.seq, cur.start) .. " > " .. move_name(cur.id), lines = lines, color = "bad" })
        return
    end

    if i - d.r < 14 then return end
    core.drop = nil
    -- Nenhum contato: saiu algo que nao alcancou, ou o botao foi apertado cedo?
    local cur
    for n = #core.acts, 1, -1 do
        local a = core.acts[n]
        if a.start <= d.last_hit then break end
        if is_normal(a.id) then cur = a end
    end
    if cur then
        if cur.main and cur.main > 0 and cur.start + cur.main <= d.r - 1 then
            push_event({ type = "caiu", kind = "longe", title = "COMBO CAIU: " .. seq_text(d.seq, cur.start) .. " > " .. move_name(cur.id), color = "bad",
                lines = { string.format("O %s saiu a tempo, mas não alcançou.", move_name(cur.id)), "Você estava longe: chegue mais perto ou troque por um golpe mais longo." } })
        end
        return
    end
    for q = d.r - 1, d.last_hit, -1 do
        local h, g = valid(q), valid(q - 1)
        local new = h and g and not is_pair(h.btn) and (h.btn & ~g.btn) or 0
        for n = 1, 2 do
            local c = n == 1 and core.sb or core.fk
            if new & (n == 1 and P_MASK or K_MASK) ~= 0 then
                for _, r in ipairs(c.rels) do
                    local since = q - r.i + 1
                    local out = last_action(n == 1 and is_boom or is_fk, i)
                    if out and out.start >= q then return end      -- saiu; so nao acertou
                    if not r.consumed and r.val >= c.ok and since >= 1 and since <= c.max then
                        local what, btn = n == 1 and "Sonic Boom" or "Flash Kick", n == 1 and "soco" or "chute"
                        push_event({ type = "caiu", kind = "sem_direcao", title = "COMBO CAIU: " .. seq_text(d.seq, i) .. " > (" .. what .. ")", color = "bad",
                            lines = { string.format("O %s não saiu. O charge estava cheio e o %s entrou a tempo (%s de %df).", what, btn, plural(since), c.max),
                                      string.format("Mas a direção era %s. O %s pede %s na hora do %s.", DIR_NAMES[h.d] or h.d, what, n == 1 and "frente (6)" or "cima (8)", btn) } })
                        return
                    end
                end
            end
        end
        if h and g then
            local edge = h.btn & ~g.btn & (P_MASK | K_MASK)
            local left = h.mg - h.af
            if edge ~= 0 and is_attack(h.act) and h.hs == 0 and left > 4 and left < 25 then
                push_event({ type = "caiu", kind = "cedo", title = "COMBO CAIU: " .. seq_text(d.seq, i), color = "bad",
                    lines = { string.format("Você apertou cedo: ainda faltavam %s para o %s acabar.", plural(math.floor(left)), move_name(h.act)),
                              string.format("O jogo só guarda o botão por 4f. Aperte %s depois.", plural(math.floor(left - 4))) } })
                return
            end
        end
    end
end

-- f: { d, back, fwd, up, down, btn, act, af, mg, hs, my_stun, ohs, obs, cc, super, sb={cur,ok,max}, fk=, sa= }
local function feed(f)
    core.i = core.i + 1
    local i, pr = core.i, core.prev
    local changed = not pr or pr.act ~= f.act or f.af < pr.af - 2
    core.hist[i % HIST] = {
        i = i, d = f.d, back = f.back, fwd = f.fwd, up = f.up, btn = f.btn, act = f.act,
        af = math.floor(f.af), mg = math.floor(f.mg), hs = f.hs, ohs = f.ohs, cc = f.cc,
        sb = f.sb and f.sb.cur or 0, fk = f.fk and f.fk.cur or 0,
    }

    if changed then
        local last = core.acts[#core.acts]
        if last and not last.finish then last.finish = i end
        core.acts[#core.acts + 1] = { id = f.act, start = i, main = is_normal(f.act) and read_main and read_main() or nil }
        if #core.acts > 40 then table.remove(core.acts, 1) end
    end
    local a = core.acts[#core.acts]
    if a and not a.free and f.mg > 0 and f.af >= f.mg then a.free = i end

    if f.sb then track_charge(core.sb, f.sb.cur, f.sb.ok, f.sb.max, changed and is_boom(f.act)) end
    if f.fk then track_charge(core.fk, f.fk.cur, f.fk.ok, f.fk.max, changed and is_fk(f.act)) end
    if f.sa then track_charge(core.sa, f.sa.cur, f.sa.ok, f.sa.max, changed and (is_sa1(f.act) or is_sa3(f.act))) end
    if core.sb.rel and core.sb.rel.i == i and core.sb.rel.val >= 20 then core.sb_big = core.sb.rel end

    -- contato: acerto novo ou bloqueio novo
    if pr and ((f.cc > pr.cc) or (f.cc >= 1 and pr.cc == 0) or (f.obs > 0 and f.obs > pr.obs) or (f.ohs > pr.ohs)) then
        core.last_contact = i
    end

    -- combo
    if f.cc > 0 then
        if not core.combo or (pr and pr.cc == 0) then
            local s = last_action(is_attack, i)
            core.combo = { seq = { { name = s and move_name(s.id) or "?", start = s and s.start or 0 } }, last_hit = i }
        elseif changed and (is_attack(f.act) or f.act == 730 or f.act == 731) then
            local s = core.combo.seq
            s[#s + 1] = { name = move_name(f.act), start = i }
        end
        if core.last_contact == i then core.combo.last_hit = i end
    end

    step_attempts(f, changed)

    if pr and pr.cc > 0 and f.cc == 0 then
        if pr.ohs > 0 and pr.ohs <= 2 and f.ohs == 0 then open_drop() end
        core.combo = nil
    end
    step_drop(f)

    if on_ready and pr then            -- no primeiro quadro apos um reset nao avisa
        local b, k = core.sb.just_ready, core.fk.just_ready
        if b or k then on_ready(b, k, f.cc > 0) end
    end
    core.prev = f
end

-- ---------------------------------------------------------------------------
-- LEITURA DO JOGO
-- Regras para nao derrubar o jogo (inclusive em versoes antigas do REFramework):
--   * a leitura so LE campos; o unico pedido feito ao jogo e tocar um som (secao SOM)
--   * nenhum sdk.hook
--   * nao guarda objetos do jogo de um quadro para o outro (so os contadores de charge)
--   * espera a luta estar rodando de forma estavel antes de ler os personagens
-- ---------------------------------------------------------------------------
local gBattle
local game = { idx = nil, active = false, timer = nil, mode = 0, mode_wait = 0, charges = nil, charge_wait = 0, paused = false }
local function f_tostring(v) return v:call("ToString()") end
local function f_value(v) return v.mValue end
local function f_raw(v) return v.v end

local function num(v)
    local t = type(v)
    if t == "number" then return v end
    if t == "boolean" then return v and 1 or 0 end
    if v == nil then return 0 end
    local ok, s = pcall(f_value, v)
    if ok and type(s) == "number" then return s end
    ok, s = pcall(f_tostring, v)
    return ok and tonumber(s) or 0
end
local function int(v) return math.floor(num(v)) end

-- numero de ponto fixo do jogo (16.16)
local use_text = false
local function fix(v)
    if type(v) == "number" then return v end
    if v == nil then return 0 end
    if not use_text then
        local ok, raw = pcall(f_raw, v)
        if ok and type(raw) == "number" then return raw / 65536 end
    end
    local ok, s = pcall(f_tostring, v)
    return ok and tonumber(s) or 0
end

local function battle(name)
    if not gBattle then gBattle = sdk.find_type_definition("gBattle") end
    local fd = gBattle and gBattle:get_field(name)
    return fd and fd:get_data(nil) or nil
end
local function singleton(name) return sdk.get_managed_singleton(name) end

local ALLOWED = { [2] = true, [6] = true, [10] = true, [24] = true }  -- treino, guia/trials, treino do WT, replay
local BLOCKED = { [14]=true,[15]=true,[16]=true,[17]=true,[18]=true,[19]=true,[25]=true,[28]=true,[29]=true }

local MODE_READERS = {
    function() return singleton("app.training.TrainingManager"):get_field("GameMode") end,
    function() return battle("Setting"):get_field("GameMode") end,
    function() return singleton("app.bFlowManager"):get_GameMode() end,
}
local function read_mode()
    local seen, allowed, blocked = 0, false, nil
    for _, fn in ipairs(MODE_READERS) do
        local ok, v = pcall(fn)
        v = ok and v ~= nil and int(v) or 0
        if BLOCKED[v] then blocked = v end
        if v ~= 0 and seen == 0 then seen = v end
        if ALLOWED[v] then allowed = true end
    end
    if blocked then return blocked, false end
    return seen, allowed
end

local function player_type(sPlayer, n) return sPlayer.mPlayerType[n].mValue end
local function find_guile(sPlayer)
    local function is_g(n)
        local ok, v = pcall(player_type, sPlayer, n)
        return ok and int(v) == GUILE_ID
    end
    if cfg.side == 2 then return is_g(0) and 0 or nil end
    if cfg.side == 3 then return is_g(1) and 1 or nil end
    if is_g(0) then return 0 end
    if is_g(1) then return 1 end
end

-- Descobre quais entradas de charge sao do Boom, Flash Kick e Super
local function read_charges(idx)
    local infos = battle("Command").StorageData.UserEngines[idx].m_charge_infos
    local list, dump = {}, {}
    for _, e in pairs(infos._entries) do
        local v = e and e.value
        if v ~= nil then
            local id = int(e.key)
            local item = { id = id, obj = v, ok = 45, max = nil, flags = nil }
            pcall(function()
                local r = v.resource
                item.ok, item.max, item.flags = int(r.ok_frame), int(r.keep_frame), int(r.ok_key_flags)
            end)
            if not item.max or item.max <= 0 then item.max = int(v.keep_frame) end
            if item.ok <= 0 then item.ok = 45 end
            list[id] = item
            dump[#dump + 1] = { id = id, ok = item.ok, janela = item.max, tecla = item.flags or -1 }
        end
    end
    local function lowest(flag, ids)
        for _, id in ipairs(ids) do if list[id] then return list[id] end end
        local best
        for _, it in pairs(list) do
            if it.flags == flag and (not best or it.id < best.id) then best = it end
        end
        return best
    end
    local out = { sb = lowest(4, { 0, 2 }), fk = lowest(2, { 5, 6 }), sa = list[8] or list[9] }
    for _, it in pairs(list) do   -- reserva: 12f = Flash Kick, 10f = Boom
        if not out.fk and it.max == 12 then out.fk = it end
        if not out.sb and it.max == 10 then out.sb = it end
    end
    if #dump ~= #diag.charges then diag.charges = dump; diag_dirty = true end
    return out
end

local function charge_now(it)
    if not it then return nil end
    return { cur = int(it.obj.charge_frame), ok = it.ok, max = it.max }
end

local now_engine, now_op, now_idx
local function f_op_action() return now_op.mpActParam.ActionPart._Engine:get_ActionID() end
local function f_main() return now_engine.mParam.action.ActionFrame.MainFrame end
read_main = function()
    once("primeira leitura de startup")
    local ok, m = pcall(f_main)
    return ok and num(m) or nil
end
count_shots = function()
    once("primeira contagem de projéteis")
    local n = 0
    pcall(function()
        for _, o in pairs(battle("Work").Global_work) do
            if o and o.owner_add ~= nil and int(o.pl_no) == now_idx then n = n + 1 end
        end
    end)
    return n
end

local dir_score = { rel = 0, abs = 0 }
local function read_frame(sPlayer, idx)
    local me, op = sPlayer.mcPlayer[idx], sPlayer.mcPlayer[1 - idx]
    local eng = me.mpActParam.ActionPart._Engine
    now_engine, now_op, now_idx = eng, op, idx
    local abs_in, rel_in = int(me.pl_input_new), int(me.pl_sw_new)
    local raw = abs_in | rel_in
    local right = (int(me.BitValue) & 128) == 128
    -- o absoluto (4 esquerda, 8 direita) convertido para o mesmo formato: 8 = tras, 4 = frente
    local a, b = abs_in & 12, rel_in & 12
    if right and (a == 4 or a == 8) then a = 12 - a end
    -- confere com o proprio charge: enquanto ele carrega, tras esta segurado
    local sb = game.charges.sb and int(game.charges.sb.obj.charge_frame) or 0
    if sb > 0 and sb >= (game.sb_last or 0) then
        if b == 8 then dir_score.rel = dir_score.rel + 1 end
        if a == 8 then dir_score.abs = dir_score.abs + 1 end
    end
    game.sb_last = sb
    local lr = dir_score.abs > dir_score.rel + 30 and a or b
    local back, fwd = lr == 8, lr == 4
    local up, down = raw & 1 ~= 0, raw & 2 ~= 0
    local v = up and 6 or down and 0 or 3
    local team = battle("Team")
    local af, mg = eng:get_ActionFrame(), eng:get_MarginFrame()
    local af_n = fix(af)
    -- confere se a leitura direta anda; se ficar sempre em zero, usa o texto do jogo
    if not use_text then
        game.af_max = math.max(game.af_max or 0, af_n)
        game.af_seen = (game.af_seen or 0) + 1
        if game.af_seen == 200 then
            use_text = game.af_max <= 0
            diag.quadro_direto = { maximo = game.af_max, usa_texto = use_text }
            diag.direcao = { relativo = dir_score.rel, absoluto = dir_score.abs }
            diag_dirty = true
        end
    end
    return {
        d = tostring(v + (back and 1 or fwd and 3 or 2)), back = back, fwd = fwd, up = up, down = down,
        btn = raw & (P_MASK | K_MASK),
        act = int(eng:get_ActionID()), af = af_n, mg = fix(mg),
        x = int(me.pos.x.v) / 6553600, ox = int(op.pos.x.v) / 6553600,
        my_stun = int(me.damage_time) + int(me.guard_time),
        hs = int(me.hit_stop), ohs = int(op.damage_time), obs = int(op.guard_time),
        cc = int(me.combo_cnt), super = team and int(team.mcTeam[idx].mSuperGauge) or 0,
        sb = charge_now(game.charges.sb), fk = charge_now(game.charges.fk), sa = charge_now(game.charges.sa),
    }
end

-- ---------------------------------------------------------------------------
-- CAIXA-PRETA: se o jogo cair, a ultima etapa fica gravada
-- ---------------------------------------------------------------------------
local trace = { versao = VERSION, iniciando = false, etapa = "carregado", segundos = 0 }
local start_crashed, sound_crashed = false, false
do
    local ok, old = pcall(json.load_file, TRACE_FILE)
    if ok and type(old) == "table" then
        pcall(json.dump_file, TRACE_OLD_FILE, old)
        if old.iniciando == true and old.versao == VERSION then   -- caiu enquanto o mod iniciava: nao tenta de novo sozinho
            start_crashed = true
            cfg.enabled = false
            save_cfg()
        end
        if old.som_em_teste == true then     -- caiu logo apos o primeiro som do jogo: usa o programa a parte
            sound_crashed = true
            cfg.sound_source = 2
            save_cfg()
        end
    end
end
local trace_next, start_left, start_until = 0, 0, nil
local function write_trace(step)
    trace.etapa = step or trace.etapa
    trace.segundos = math.floor(os.clock())
    trace.quadro, trace.modo, trace.ativo = core.i, game.mode, game.active
    trace.janela = cfg.window
    trace.direcao = dir_score.rel .. "/" .. dir_score.abs
    pcall(json.dump_file, TRACE_FILE, trace)
end
-- grava antes da primeira vez de cada coisa na sessao
local done_once = {}
once = function(name)
    if done_once[name] then return end
    done_once[name] = true
    write_trace("antes de: " .. name)
end
-- nos primeiros quadros grava cada etapa antes de executar
local function step(name)
    if start_left > 0 then write_trace(name) end
end

-- ---------------------------------------------------------------------------
-- SOM: 1 = efeitos do proprio jogo; 2 = programa a parte (reframework/guile_som)
-- No modo 1 o pedido entra numa fila e toca uma vez, fora da leitura da luta.
-- So chama as funcoes do jogo se elas tiverem o formato esperado.
-- ---------------------------------------------------------------------------
local SFX = {
    { 18203, "Brilho do Boom perfeito" },
    { 18212, "Brilho do Flash Kick perfeito" },
    { 400,   "Golpe leve" },
    { 402,   "Golpe forte" },
    { 320,   "Impacto de queda" },
    { 18200, "Sonic Boom" },
}
local snd = { n = 0, helper = nil, last = nil, seen = 0, check = 0,
              queue = nil, map = nil, ids = {}, pick = 1, status = "ainda não tocou", clear_at = nil, fails = 0, off = false }

local function component(go, name)
    return go:call("getComponent(System.Type)", sdk.typeof(name))
end
local function player_object(idx) return battle("PBManager").Players[idx]:get_GameObject() end

local function sound_methods(box)
    local td = box:get_type_definition()
    local found, create, trigger = {}, nil, nil
    while td do
        for _, m in pairs(td:get_methods()) do
            local name = m:get_name()
            if name == "createRequestInfo" or name == "trigger" then
                local types, by_value = {}, {}
                for _, p in pairs(m:get_param_types()) do
                    types[#types + 1] = p:get_full_name()
                    by_value[#types] = p:is_value_type()
                end
                found[#found + 1] = name .. "(" .. table.concat(types, ", ") .. ")"
                if name == "trigger" and #types == 1 and types[1] == "soundlib.SoundManager.RequestInfo" then trigger = trigger or m end
                if name == "createRequestInfo" and #types == 10 and types[2] == "via.GameObject" and types[3] == "via.GameObject"
                    and types[5] == "System.Boolean" and types[6] == "System.Boolean" and not by_value[9] and not by_value[10] then
                    create = create or m
                end
            end
        end
        td = td:get_parent_type()
    end
    diag.sound.funcoes = found
    diag.sound.formato_ok = (create ~= nil and trigger ~= nil)
    diag_dirty = true
    return create, trigger
end

local function sound_setup(idx)
    snd.map = nil
    local go = player_object(idx)
    local ref = component(go, "app.sound.SoundBattleObjectAccessor")["<BattleObjectRef>k__BackingField"]
    local ok_go, inner = pcall(function() return ref:get_GameObject() end)
    local box = component(ok_go and inner or ref, "app.sound.SoundContainerApp")
    local create, trigger = sound_methods(box)
    if not create or not trigger then error("as funções de som do jogo têm outro formato", 0) end
    local map, ids = {}, {}
    for _, e in pairs(box:get_RequestRefTable().SeRequestDataDictionary._entries) do
        local r = e and e.value
        if r ~= nil then
            local uid = int(r.UniqueID)
            if map[uid] == nil then ids[#ids + 1] = uid end
            map[uid] = num(r.TriggerId)
        end
    end
    table.sort(ids)
    local index = {}
    for n, t in pairs(box._TriggerInfoList._items) do
        if t ~= nil then
            local id = num(t._TriggerId)
            if index[id] == nil then index[id] = { n = n, hash = t._OffsetJointHash } end
        end
    end
    snd.box, snd.obj, snd.addr, snd.create, snd.trigger = box, go, go:get_address(), create, trigger
    snd.map, snd.index, snd.ids = map, index, ids
    snd.pick = math.min(snd.pick, math.max(1, #ids))
    diag.sound.total = #ids
    if cfg.sfx_number > 0 then
        local id = ids[cfg.sfx_number]
        diag.sound.escolhido = { numero = cfg.sfx_number, id = id or -1, existe_id_igual_ao_numero = map[cfg.sfx_number] ~= nil }
        if id then cfg.sfx_boom, cfg.sfx_fk, snd.pick = id, id, cfg.sfx_number end
        cfg.sfx_number = 0
        save_cfg()
    end
    diag_dirty = true
end

local function play_now(what)      -- "boom", "flash" ou o id de um som
    if not snd.map or player_object(game.idx):get_address() ~= snd.addr then sound_setup(game.idx) end
    local id = what == "boom" and cfg.sfx_boom or what == "flash" and cfg.sfx_fk or what
    local trig = snd.map[id]
    local info = trig and snd.index[trig]
    if not info then error("o som " .. id .. " não existe neste Guile", 0) end
    local req = snd.create:call(snd.box, info.n, snd.obj, snd.obj, info.hash, false, false, 0, 0, nil, nil)
    if req == nil then error("o jogo não criou o pedido de som", 0) end
    req:add_ref()
    req["<Container>k__BackingField"] = snd.box
    snd.trigger:call(snd.box, req)
    return id
end

local function pump_sound()
    local now = os.clock()
    if snd.clear_at and now >= snd.clear_at then
        snd.clear_at, trace.som_em_teste = nil, false
        write_trace("estável")
    end
    local id = snd.queue
    if not id or not game.active or not game.charges then return end
    snd.queue = nil
    if snd.off then return end
    if not snd.tested then               -- primeiro som da sessao: marca antes, desmarca 3 s depois
        snd.tested, trace.som_em_teste, snd.clear_at = true, true, now + 3
        write_trace("tocando o primeiro som do jogo")
    end
    local ok, err = pcall(play_now, id)
    if ok then
        snd.fails, snd.status = 0, "tocou o som " .. tostring(err)
        diag.sound.tocou = (diag.sound.tocou or 0) + 1
    else
        snd.map, snd.fails, snd.status = nil, snd.fails + 1, "não tocou: " .. tostring(err)
        if snd.fails >= 3 then snd.off = true end
        note_error("som", err)
    end
end

local function ring_file(kind)
    snd.n = snd.n + 1
    pcall(json.dump_file, "guile_som_" .. kind .. ".json", { n = snd.n })
end
local function game_sound(id)
    snd.queue = id
    if not game.active then snd.status = "entre no treino com o Guile para ouvir" end
end
local function ring(kind)      -- "boom" ou "flash"
    if cfg.sound_source == 2 then return ring_file(kind) end
    game_sound(kind)
end
-- O programa de som atualiza um arquivo a cada segundo; se parou, esta fechado
local function helper_running()
    local now = os.clock()
    if now >= snd.check then
        snd.check = now + 1.5
        local ok, t = pcall(json.load_file, "guile_som_ativo.json")
        local n = ok and type(t) == "table" and t.n or nil
        if n ~= nil and n ~= snd.last then
            if snd.last ~= nil then snd.seen = now end
            snd.last = n
        end
        snd.helper = snd.seen > 0 and now - snd.seen < 5
    end
    return snd.helper
end

on_ready = function(boom, fk, in_combo)
    if not cfg.sound or (cfg.sound_combo and not in_combo) then return end
    if boom and cfg.sound_boom then ring("boom")
    elseif fk and cfg.sound_fk then ring("flash") end
end

-- ---------------------------------------------------------------------------
-- LOOP
-- ---------------------------------------------------------------------------
local function deactivate()
    if game.active then
        reset_core()
        game.active, game.idx, game.timer, game.charges = false, nil, nil, nil
        now_engine, now_op = nil, nil
        snd.map, snd.box, snd.obj, snd.queue = nil, nil, nil, nil
        write_trace("fora do treino")
    end
    game.timer, game.steady = nil, 0
    if trace.iniciando then
        trace.iniciando, start_left, start_until = false, 0, nil
        write_trace()
    end
end

local function flush_log(force)
    if not log_dirty then return end
    if not force and (os.clock() - log_dirty < 0.5 or (core.prev and core.prev.cc > 0)) then return end
    log_dirty = nil
    local out = {}
    for n, e in ipairs(events) do
        out[n] = { i = e.i, tipo = e.type, motivo = e.kind, titulo = e.title, texto = e.lines, quadros = e.type ~= "ok" and e.frames or nil }
    end
    pcall(json.dump_file, LOG_FILE, { versao = VERSION, formato = "quadro|direcao|botoes|acao/quadro|boom|flash|combo|hitstun|hitstop", avisos = out })
end

local function read_pause() return singleton("app.PauseManager"):get_field("_CurrentPauseTypeBit") end
local function read_timer() return battle("Game").stage_timer end

-- RESET DO TREINO: limpa a explicacao da tela e recomeca a analise do zero.
-- O contador da luta nem sempre volta, entao confere varios sinais.
local cards_after = 0                    -- so mostra avisos criados depois desta hora
local reset_seen = { contador = 0, pedido = 0, salto = 0, corte = 0 }
local function on_reset(why)
    reset_seen[why] = reset_seen[why] + 1
    trace.resets = reset_seen
    cards_after = os.clock()
    reset_core()
    game.charge_wait = 0
end
local function read_refresh()
    return singleton("app.training.TrainingManager"):get_field("_IsReqRefresh") == true
end
local function idle_op()
    local ok, a = pcall(f_op_action)
    return ok and a ~= nil and int(a) <= 4
end
local function find_reset(f, pr, jump)
    if not pr or is_sa3(f.act) or is_sa3(pr.act) then return nil end
    -- salto: em luta normal ninguem anda mais de 0,6 em um quadro
    local limit = 1.0 + 0.6 * math.max(0, jump - 1)
    if math.abs(f.x - pr.x) > limit or math.abs(f.ox - pr.ox) > limit then return "salto" end
    -- corte: golpe ou hitstun interrompido no meio, com os dois parados em seguida
    local cut_me  = is_attack(pr.act) and pr.mg > 0 and pr.af < pr.mg - 3 and f.act <= 4
    local cut_op  = pr.ohs > 3 and f.ohs == 0 and f.act <= 4
    if (cut_me or cut_op) and idle_op() then return "corte" end
end

local function tick()
    if not cfg.enabled then return deactivate() end
    game.mode_wait = game.mode_wait - 1
    if game.mode_wait <= 0 then
        game.mode_wait = 20
        game.mode, game.allowed = read_mode()
        if diag.mode ~= game.mode then diag.mode = game.mode; diag_dirty = true end
        flush_diag()
    end
    if not game.allowed then return deactivate() end

    if game.active then
        local rok, asked = pcall(read_refresh)
        asked = rok and asked
        if asked and not game.asked then on_reset("pedido") end
        game.asked = asked
    end

    -- so comeca depois de 1,5 s de luta rodando sem parar (evita ler durante o carregamento)
    local ok, t = pcall(read_timer)
    if not ok or t == nil then return end
    t = int(t)
    if t == game.timer then
        game.still = (game.still or 0) + 1
        if game.active then
            local pok, bit = pcall(read_pause)
            bit = pok and bit ~= nil and int(bit) or 64
            game.paused = not (bit == 64 or bit == 2112 or bit == 0)
        end
        return                                      -- luta parada: nao conta quadro
    end
    local jump = game.timer and (t - game.timer) or 1
    game.timer, game.paused = t, false
    if jump < 0 or jump > 4 then                    -- posicao resetada / novo round
        on_reset("contador")
        game.charges = nil
        game.steady = 0
        return
    end
    game.steady = (game.steady or 0) + 1
    if game.steady < (game.active and 10 or 90) then return end

    if not game.active then
        start_left, start_until = 4, os.clock() + 6
        trace.iniciando = true
        cards_after = os.clock()          -- nada de avisos de uma sessao anterior
        write_trace("lendo os personagens")
    end
    local sPlayer = battle("Player")
    if not sPlayer or not sPlayer.mcPlayer or not sPlayer.mcPlayer[0] or not sPlayer.mcPlayer[0].mpActParam then return deactivate() end
    local idx = find_guile(sPlayer)
    if not idx then
        trace.etapa = "sem Guile na luta"
        return deactivate()
    end
    if game.idx ~= idx or not game.active then
        reset_core()
        game.idx, game.active, game.charges = idx, true, nil
    end

    game.charge_wait = game.charge_wait - 1
    if game.charge_wait <= 0 or not game.charges then
        game.charge_wait = 60
        step("lendo os charges")
        game.charges = read_charges(idx)
    end
    step("lendo o quadro")
    local f = read_frame(sPlayer, idx)
    local why = find_reset(f, core.prev, jump)
    if why then on_reset(why) end
    step("analisando")
    feed(f)
    step("desenhando")
    if start_left > 0 then start_left = start_left - 1 end
end

local function housekeeping()
    local now = os.clock()
    if cfg_dirty_at and now - cfg_dirty_at > 0.7 then cfg_dirty_at = nil; save_cfg() end
    flush_log(false)
    if start_until and now >= start_until then
        start_until, trace.iniciando = nil, false
        write_trace("estável")
    elseif game.active and now >= trace_next then
        trace_next = now + 5
        write_trace(not start_until and "estável" or nil)
    end
end

-- ---------------------------------------------------------------------------
-- DESENHO
-- ---------------------------------------------------------------------------
local C = {  -- 0xAABBGGRR
    bg = 0xC0181410, line = 0xFF5A5048, text = 0xFFF2F2F2,
    fill = 0xFFD89030, ready = 0xFF5AC840, window = 0xFF30A8FF, bad = 0xFF5858F0,
    good = 0xFF6AE070, info = 0xFFE8C070, shadow = 0xE0000000,
}
local ACCENTS = { ["á"]="a",["à"]="a",["ã"]="a",["â"]="a",["é"]="e",["ê"]="e",["í"]="i",["ó"]="o",["õ"]="o",["ô"]="o",["ú"]="u",["ç"]="c",
    ["Á"]="A",["À"]="A",["Ã"]="A",["Â"]="A",["É"]="E",["Ê"]="E",["Í"]="I",["Ó"]="O",["Õ"]="O",["Ô"]="O",["Ú"]="U",["Ç"]="C" }
local function tx(s)
    if not cfg.no_accents then return s end
    return (s:gsub("[\xC3][\x80-\xBF]", ACCENTS))
end

-- FONTE: em versoes antigas do REFramework, cada tamanho carregado sem faixa de
-- letras inclui chines, japones e coreano inteiros. Dois ou tres tamanhos ja
-- passam do limite de textura do DirectX 12 (16384) e o jogo fecha. Por isso:
--   * uma unica fonte, so com letras latinas
--   * carregada aqui, na abertura do script, nunca durante a luta
-- Versoes novas aceitam o tamanho direto e nao precisam carregar nada.
local BASE_PX = 20
local has_size_api = imgui.push_font_size ~= nil
local font_px, font_id = BASE_PX, nil
do
    local h = cfg.screen_h
    if h < 600 then
        local ok, ds = pcall(imgui.get_display_size)
        h = ok and ds and ds.y or 0
    end
    if h < 600 then h = 1080 end
    font_px = math.max(12, math.min(60, math.floor(BASE_PX * h / 1080 * cfg.scale + 0.5)))
    if not has_size_api then
        local ok, f = pcall(imgui.load_font, nil, font_px, { 0x0020, 0x00FF, 0 })
        if ok then font_id = f else note_error("fonte", f) end
    end
end
local function with_font(fn)
    local pushed = false
    if has_size_api then pushed = pcall(imgui.push_font_size, font_px)
    elseif font_id then pushed = pcall(imgui.push_font, font_id) end
    local ok, err = pcall(fn)
    if pushed then pcall(imgui.pop_font) end
    if not ok then error(err, 0) end
end
local function text(s, x, y, color)
    draw.text(s, x + 1, y + 1, C.shadow)
    draw.text(s, x, y, color)
end
local function width(s) return imgui.calc_text_size(s).x end

local function wrap(s, max)
    local out, line = {}, ""
    for w in s:gmatch("%S+") do
        local try = line == "" and w or (line .. " " .. w)
        if line ~= "" and width(try) > max then out[#out + 1] = line; line = w else line = try end
    end
    if line ~= "" then out[#out + 1] = line end
    return out
end

local function draw_bar(label, c, x, y, w, h, u)
    draw.filled_rect(x, y, w, h, C.bg)
    local left, status, color = window_left(c), nil, C.text
    local ratio, fill = math.min(1, c.cur / c.ok), C.fill
    if left > 0 then
        ratio, fill, status = left / c.max, C.window, "SOLTOU: " .. left .. "f"
    elseif c.cur >= c.ok then
        fill, status = C.ready, "PRONTO"
    elseif c.rel and not c.rel.consumed and c.rel.val >= 20 and c.rel.val < c.ok and c.cur < 15 and core.i - c.rel.i < 45 then
        status, color = "faltou " .. (c.ok - c.rel.val) .. "f", C.bad
    else
        status = c.cur .. " / " .. c.ok
    end
    if ratio > 0 then draw.filled_rect(x, y, w * ratio, h, fill) end
    draw.outline_rect(x, y, w, h, C.line)
    text(tx(label), x + 8 * u, y + 3 * u, C.text)
    local s = tx(status)
    text(s, x + w - width(s) - 8 * u, y + 3 * u, color)
end

-- Escolhe os cartoes: um acerto nunca tira uma explicacao de erro da tela
local function pick_cards()
    local out, left, now = {}, cfg.max_cards, os.clock()
    for pass = 1, 2 do
        for _, e in ipairs(events) do
            if left <= 0 then return out end
            local fresh = cfg.keep_cards or now - e.clock <= (e.brief and 2.5 or cfg.card_seconds)
            if (pass == 1) == (e.type ~= "ok") and fresh and e.clock > cards_after then
                out[e], left = true, left - 1
            end
        end
    end
    return out
end
local function draw_hud()
    if not game.active or game.paused then return end
    local ds = imgui.get_display_size()
    if not ds or ds.x <= 0 then return end
    if ds.y >= 600 and math.abs(ds.y - cfg.screen_h) > 1 then cfg.screen_h = math.floor(ds.y); cfg_dirty_at = os.clock() end
    if has_size_api then font_px = math.max(12, math.min(60, math.floor(BASE_PX * ds.y / 1080 * cfg.scale + 0.5))) end

    local u = font_px / BASE_PX       -- tudo acompanha o tamanho real da letra
    local w, h, gap = 300 * u, 28 * u, 10 * u
    local x0, y = cfg.x * ds.x - w - gap / 2, cfg.y * ds.y

    if cfg.show_bars then
        with_font(function()
            draw_bar("SONIC BOOM", core.sb, x0, y, w, h, u)
            draw_bar("FLASH KICK", core.fk, x0 + w + gap, y, w, h, u)
            if cfg.show_super and game.charges and game.charges.sa then
                draw_bar("SA1 / SA3", core.sa, x0, y + h + gap, w * 2 + gap, h, u)
            end
        end)
        y = y + h + gap
        if cfg.show_super and game.charges and game.charges.sa then y = y + h + gap end
    end

    if not cfg.show_cards then return end
    local visible_cards = pick_cards()
    local cw = w * 2 + gap
    for _, e in ipairs(events) do
        if visible_cards[e] then
            local key = cw .. (cfg.no_accents and "a" or "b")
            if e.wrap_key ~= key or not e.wrap then
                once("primeiro cartão de texto")
                e.wrap_key, e.wrap = key, { title = {}, body = {} }
                with_font(function()
                    e.wrap.title = wrap(tx(e.title), cw - 24 * u)
                    for _, l in ipairs(e.lines) do for _, p in ipairs(wrap(tx(l), cw - 24 * u)) do table.insert(e.wrap.body, p) end end
                end)
            end
            local th, bh = 27 * u, 25 * u
            local ch = #e.wrap.title * th + #e.wrap.body * bh + 14 * u
            draw.filled_rect(x0, y, cw, ch, C.bg)
            draw.filled_rect(x0, y, 5 * u, ch, C[e.color] or C.info)
            local ty = y + 6 * u
            with_font(function()
                for _, l in ipairs(e.wrap.title) do text(l, x0 + 14 * u, ty, C[e.color] or C.info); ty = ty + th end
                for _, l in ipairs(e.wrap.body) do text(l, x0 + 14 * u, ty, C.text); ty = ty + bh end
            end)
            y = y + ch + gap
        end
    end
end

-- ---------------------------------------------------------------------------
-- JANELA DE OPCOES (separada do REFramework). F8 abre e fecha a qualquer hora.
-- ---------------------------------------------------------------------------
local VK_F8 = 0x77
local win = { pinned = false, f8 = false }

local function framework_open()
    local ok, v = pcall(function() return reframework:is_drawing_ui() end)
    return ok and v == true
end
local function window_visible() return cfg.window and (win.pinned or framework_open()) end

local function changed_cfg() cfg_dirty_at = os.clock() end
local function check(label, key)
    local ch, v = imgui.checkbox(tx(label), cfg[key])
    if ch then cfg[key] = v; changed_cfg() end
    return ch
end
local function slide(label, key, lo, hi, is_int)
    local fn = is_int and imgui.slider_int or imgui.slider_float
    local ch, v = fn(tx(label), cfg[key], lo, hi)
    if ch then cfg[key] = v; changed_cfg() end
end
-- Cada secao fecha a propria arvore mesmo se algo falhar
local function section(label, fn)
    if imgui.tree_node(tx(label)) then
        local ok, err = pcall(fn)
        imgui.tree_pop()
        if not ok then note_error("janela/" .. label, err) end
    end
end
local function pick_sound(label, key)
    local cur, names = nil, {}
    for n, s in ipairs(SFX) do
        names[n] = tx(s[2])
        if s[1] == cfg[key] then cur = n end
    end
    if not cur then
        local label = "Som " .. cfg[key]
        for n, id in ipairs(snd.ids) do if id == cfg[key] then label = tx("Nº " .. n .. " da lista") end end
        names[#names + 1] = label
        cur = #names
    end
    local ch, v = imgui.combo(tx(label), cur, names)
    if ch and SFX[v] and SFX[v][1] ~= cfg[key] then cfg[key] = SFX[v][1]; changed_cfg(); game_sound(cfg[key]) end
end
local function sec_browse()
    if #snd.ids == 0 then imgui.text(tx("Toque um som primeiro para carregar a lista.")); return end
    local ch, v = imgui.slider_int(tx("Número"), snd.pick, 1, #snd.ids)
    if ch then snd.pick = math.max(1, math.min(#snd.ids, v)) end
    if imgui.button("< Anterior") then snd.pick = math.max(1, snd.pick - 1); game_sound(snd.ids[snd.pick]) end
    imgui.same_line()
    if imgui.button("Ouvir") then game_sound(snd.ids[snd.pick]) end
    imgui.same_line()
    if imgui.button(tx("Próximo >")) then snd.pick = math.min(#snd.ids, snd.pick + 1); game_sound(snd.ids[snd.pick]) end
    if imgui.button("Usar no Boom") then cfg.sfx_boom = snd.ids[snd.pick]; changed_cfg() end
    imgui.same_line()
    if imgui.button("Usar no Flash Kick") then cfg.sfx_fk = snd.ids[snd.pick]; changed_cfg() end
    imgui.text(tx("Som " .. snd.ids[snd.pick] .. ", " .. snd.pick .. " de " .. #snd.ids))
end
local function sec_sound()
    if sound_crashed then
        imgui.text(tx("O jogo fechou logo depois do primeiro som na última vez."))
        imgui.text(tx("Por segurança, troquei para o programa à parte."))
    end
    check("Avisar com som", "sound")
    local ch, v = imgui.combo("Origem", cfg.sound_source, { "Som do jogo", tx("Programa à parte") })
    if ch then cfg.sound_source = v; sound_crashed = false; changed_cfg() end
    check("Som do Sonic Boom", "sound_boom")
    check("Som do Flash Kick", "sound_fk")
    check("Tocar só durante combo", "sound_combo")
    slide("Avisar antes (frames)", "lead", 0, 15, true)
    if imgui.button("Testar Boom") then ring("boom") end
    imgui.same_line()
    if imgui.button("Testar Flash Kick") then ring("flash") end
    if cfg.sound_source == 1 then
        pick_sound("Boom", "sfx_boom")
        pick_sound("Flash Kick", "sfx_fk")
        section("Ouvir todos os sons", sec_browse)
        if snd.off then imgui.text(tx("Som do jogo desligado nesta sessão: falhou 3 vezes.")) end
        imgui.text(tx("Situação: " .. snd.status))
    elseif helper_running() then
        imgui.text(tx("Programa de som: ligado."))
    else
        imgui.text(tx("Programa de som: desligado."))
        imgui.text(tx("Abra 'Ligar som do Guile.bat' em reframework, pasta guile_som."))
    end
end
local function sec_screen()
    check("Barras de charge", "show_bars")
    check("Barra dos supers", "show_super")
    check("Explicações", "show_cards")
    check("Mostrar também os acertos", "show_success")
    check("Manter as explicações até reiniciar", "keep_cards")
    if not cfg.keep_cards then slide("Tempo na tela (s)", "card_seconds", 2, 30, true) end
    if imgui.button("Limpar a tela agora") then cards_after = os.clock() end
    slide("Explicações por vez", "max_cards", 1, 5, true)
    slide("Posição X", "x", 0.15, 0.85)
    slide("Posição Y", "y", 0.0, 0.9)
    slide("Tamanho", "scale", 0.6, 2.0)
    if not has_size_api then imgui.text(tx("O tamanho muda na próxima vez que o jogo abrir.")) end
    check("Sem acentos", "no_accents")
end
local function sec_history()
    if imgui.button(tx("Limpar")) then events = {}; log_dirty = os.clock(); flush_log(true) end
    if #events == 0 then imgui.text(tx("Nada ainda.")) end
    for n, e in ipairs(events) do
        if n > 15 then break end
        imgui.text(tx(e.title))
        for _, l in ipairs(e.lines) do imgui.text("   " .. tx(l)) end
    end
end
local function sec_errors()
    for _, e in ipairs(diag.errors) do imgui.text((e:gsub("%%", ""))) end
end

local function draw_window()
    if not window_visible() then return end
    imgui.set_next_window_pos(Vector2f.new(60, 140), 4, Vector2f.new(0, 0))   -- 4 = so na primeira vez
    imgui.set_next_window_size(Vector2f.new(460, 480), 4)
    local open = imgui.begin_window("Guile Charge Coach", true, 0)
    local ok, err = pcall(function()
        if check("Mod ligado", "enabled") then start_crashed = false end
        if start_crashed then
            imgui.text(tx("O jogo fechou enquanto o mod iniciava na última vez."))
            imgui.text(tx("Por segurança ele ficou desligado. Marque acima para tentar de novo."))
        end
        imgui.text(tx(game.active and ("Lendo o Guile do P" .. (game.idx + 1)) or "Parado: abra o treino, os trials ou um replay com o Guile"))
        local ch, v = imgui.combo("Lado", cfg.side, { tx("Automático"), "P1", "P2" })
        if ch then cfg.side = v; changed_cfg() end
        section("Som", sec_sound)
        section("Tela", sec_screen)
        section("Histórico", sec_history)
        if #diag.errors > 0 then section("Erros", sec_errors) end
        imgui.text(tx("F8 abre e fecha esta janela."))
    end)
    imgui.end_window()
    if not ok then note_error("janela", err) end
    if open == false then cfg.window, win.pinned = false, false; changed_cfg() end
end

local function hotkey()
    local ok, down = pcall(function() return reframework:is_key_down(VK_F8) end)
    down = ok and down == true
    if down and not win.f8 then
        if window_visible() then cfg.window, win.pinned = false, false
        else cfg.window, win.pinned = true, true end
        changed_cfg()
    end
    win.f8 = down
end

local STEPS = { { "tick", tick }, { "som", pump_sound }, { "hud", draw_hud }, { "tecla", hotkey }, { "janela", draw_window }, { "rotina", housekeeping } }
re.on_frame(function()
    for _, s in ipairs(STEPS) do
        local ok, err = pcall(s[2])
        if not ok then note_error(s[1], err) end
    end
end)

-- No menu do REFramework fica so o atalho para abrir a janela
re.on_draw_ui(function()
    local ch, v = imgui.checkbox("Guile Charge Coach (F8)", cfg.window)
    if ch then cfg.window = v; if not v then win.pinned = false end; changed_cfg() end
end)

if re.on_script_reset then
    re.on_script_reset(function()
        trace.iniciando, trace.som_em_teste = false, false
        flush_log(true); flush_diag(); save_cfg(); write_trace("scripts recarregados")
    end)
end

pcall(function()
    diag.reframework = { commit = reframework.get_commit_hash(), data = reframework.get_build_date(), contagem = reframework.get_commit_count() }
end)
diag.fonte = { api_nova = has_size_api, tamanho = font_px }
diag_dirty = true
