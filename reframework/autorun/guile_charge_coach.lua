-- =============================================================================
-- Guile Charge Coach for Street Fighter 6 (REFramework script)
-- Shows Guile's charge read straight from the game, plays a sound when it is
-- ready and explains why a special did not come out or why a combo dropped.
--
-- Works only in Training, Character Guide / Combo Trials and Replays.
-- Stays off in every online mode.
-- Only READS game data and plays one sound: it never presses a button or
-- changes anything in the fight.
--
-- Copyright (C) 2026 dan_mineiro
-- SPDX-License-Identifier: GPL-3.0-only
-- Free software under the GNU General Public License v3.0, without any
-- warranty. See the LICENSE file or <https://www.gnu.org/licenses/>.
-- =============================================================================

local VERSION     = "1.10.0"
local DEFAULT_LANG = 1      -- 1 = English, 2 = Portuguese (each download changes only this line)

local CONFIG_FILE = "guile_coach_config.json"
local LOG_FILE    = "guile_coach_log.json"
local DIAG_FILE   = "guile_coach_diag.json"
local TRACE_FILE  = "guile_coach_trace.json"
local TRACE_OLD_FILE = "guile_coach_trace_previous.json"
local GUILE_ID    = 18

-- ---------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------
local DEFAULTS = {
    config_version = 5,
    lang         = DEFAULT_LANG,
    enabled      = true,
    focus        = 1,      -- 1 = everything, 2 = only perfect Sonic Booms in combos
    window       = true,   -- options window
    side         = 1,      -- 1 = automatic, 2 = P1, 3 = P2
    show_bars    = true,
    show_super   = false,
    show_cards   = true,
    show_success = true,
    show_score   = true,   -- hits and misses of the last attempts
    max_errors   = 2,      -- most mistakes on screen at the same time
    keep_cards   = true,   -- explanations stay until the training reset
    card_seconds = 9,      -- only used when keep_cards is off
    x            = 0.5,
    y            = 0.19,
    scale        = 1.0,
    screen_h     = 0,      -- last screen height seen (sets the font size)
    no_accents   = false,
    sound        = true,
    sfx_boom     = 297,
    sfx_fk       = 297,
    sound_boom   = true,
    sound_fk     = true,
    sound_combo  = false,  -- play only during a combo
    lead         = 0,      -- warn N frames before the charge is ready
}

local cfg = {}
do
    local ok, saved = pcall(json.load_file, CONFIG_FILE)
    saved = (ok and type(saved) == "table") and saved or {}
    for k, v in pairs(DEFAULTS) do
        if type(saved[k]) == type(v) then cfg[k] = saved[k] else cfg[k] = v end
    end
end
local cfg_dirty_at
local function save_cfg() pcall(json.dump_file, CONFIG_FILE, cfg) end

-- Every text the player sees goes through here
local function tr(en, pt) return cfg.lang == 2 and pt or en end

-- ---------------------------------------------------------------------------
-- Errors and diagnostics (saved to reframework/data to help bug reports)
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
-- Guile's moves (action id -> name)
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
    if in_range(a, 700, 725) then return tr("throw", "agarrão") end
    if in_range(a, 850, 857) then return "Drive Impact" end
    return tr("move ", "golpe ") .. tostring(a)
end

-- ---------------------------------------------------------------------------
-- CORE: takes one frame at a time and creates the explanations. Never touches the game.
-- ---------------------------------------------------------------------------
local P_MASK, K_MASK = 16 | 32 | 64, 128 | 256 | 512
local HIST = 200

local core = {}
local function new_charge(back)
    return { back = back, cur = 0, ok = 45, max = back and 10 or 12, seg = 0, zero = 0, full = nil, rel = nil, spent = 0, rels = {} }
end
local events = {}       -- explanations (newest first)
local score = {}        -- last attempts, newest last: true = it worked
local log_dirty         -- time of the last explanation not saved yet
local on_ready          -- called when a charge becomes ready
local read_main, count_shots   -- reads done only when needed
local once                     -- crash recorder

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

-- Decides if an attempt counts in the current mode, and if it was good
local function count(ev)
    if ev.good ~= nil or (cfg.focus == 2 and not ev.boom_combo) then return end
    ev.good = ev.type == "ok" and (cfg.focus ~= 2 or ev.kind == "perfect")
    if ev.again and #score > 0 then score[#score] = ev.good      -- the same special, now with its result
    else
        score[#score + 1] = ev.good
        if #score > 10 then table.remove(score, 1) end
    end
end

local function push_event(ev)
    ev.i, ev.clock = core.i, os.clock()
    -- keep the last frames for later analysis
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
    count(ev)
    return ev
end

local function fr(n) return tostring(n) .. "f" end

-- SHORT VERSION of each explanation, drawn on screen. The full text goes to the log file.
--   head: what went wrong   amount: by how much   hint: what to do about it
--   combo: moves that came before   keys: the command. The wrong part is marked with bad.
local SHORT = { ["Drive Rush (cancel)"] = "DRC", ["Drive Rush"] = "DR", ["Drive Impact"] = "DI", ["Sonic Boom"] = "Boom",
    ["Sonic Boom OD"] = "Boom OD", ["Flash Kick"] = "FK", ["Sonic Blade"] = "Blade", ["Sonic Cross"] = "Cross" }
local function short(name) return SHORT[name] or name end

-- first, last: positions of the wrong part. dir: direction that was really held there.
local function command(p, first, last, dir)
    local keys = p.kind == "SB" and { "4", "6", "P" } or p.kind == "FK" and { "2", "8", "K" }
        or { "4", "6", "4", "6", p.what == "SA1" and "P" or "K" }
    local out = {}
    for n, k in ipairs(keys) do
        local bad = first ~= nil and n >= first and n <= (last or first)
        out[n] = { key = bad and dir or k, bad = bad }
    end
    return out
end
local function combo_of(list, before)
    local t = {}
    for _, m in ipairs(list) do if m.start < before then t[#t + 1] = { text = short(m.name) } end end
    return t
end
local function with_bad(list, name)
    list[#list + 1] = { text = name, bad = true }
    return list
end
local function button_name(edge)
    for _, b in ipairs({ { 16, "LP" }, { 32, "MP" }, { 64, "HP" }, { 128, "LK" }, { 256, "MK" }, { 512, "HK" } }) do
        if edge & b[1] ~= 0 then return b[2] end
    end
    return "?"
end

-- Updates one charge counter and remembers how it was released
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

-- Frames left to press the button after releasing (0 = closed)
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

-- Explains why the charge was short
local function explain_short(c, rel, what, dir)
    local miss = c.ok - rel.val
    local hint = string.format(tr("Hold %s longer.", "Segure %s por mais tempo."), dir)
    local out = { string.format(tr("Charge: %d of %df. You were %s short.", "Charge: %d de %df. Faltaram %s."), rel.val, c.ok, fr(miss)) }
    local b = rel.before
    local sp = last_action(is_special, rel.seg)
    if b and not b.consumed and b.val >= 8 and b.val < c.ok and rel.seg - b.i <= 15
        and not (sp and sp.start >= b.i) then
        out[2] = string.format(tr("The charge was lost midway: you let go of %s for %s when you already had %s.", "O charge zerou no meio: você soltou %s por %s quando já tinha %s."),
            dir, fr(math.max(1, rel.seg - b.i)), fr(b.val))
        hint = string.format(tr("You let go of %s midway.", "Você soltou %s no meio."), dir)
    elseif sp and rel.seg - sp.start <= 70 then
        local idle = math.max(0, rel.seg - sp.start - 1)
        if idle >= miss then
            out[2] = string.format(tr("After %s you took %s to hold %s again. Start %s earlier.", "Depois do %s você levou %s para voltar a segurar %s. Volte %s antes."),
                move_name(sp.id), fr(idle), dir, fr(miss))
            hint = string.format(tr("Start holding %s sooner.", "Volte a segurar %s mais cedo."), dir)
        elseif idle > 0 then
            out[2] = string.format(tr("After %s you took %s to hold %s again. Even with no delay you would be %s short: delay the %s or add one more hit first.", "Depois do %s você levou %s para voltar a segurar %s. Mesmo voltando na hora faltariam %s: atrase o %s ou use mais um golpe antes."),
                move_name(sp.id), fr(idle), dir, fr(miss - idle), what)
            hint = string.format(tr("Hold %s sooner and delay the %s.", "Segure %s mais cedo e atrase o %s."), dir, short(what))
        else
            out[2] = string.format(tr("You started holding again on time, but there was not enough time: delay the %s by %s or add one more hit first.", "Você voltou a segurar na hora certa. Falta tempo: atrase o %s %s ou use mais um golpe antes."), what, fr(miss))
            hint = string.format(tr("Delay the %s or add one more hit.", "Atrase o %s ou use mais um golpe."), short(what))
        end
    else
        out[2] = string.format(tr("Hold %s for %s more before letting go.", "Segure %s por mais %s antes de soltar."), dir, fr(miss))
    end
    return out, hint
end

-- The opponent was being hit between the button and the result
local function in_combo(p)
    for q = p.i, core.i do
        local h = valid(q)
        if h and h.cc > 0 then return true end
    end
    return false
end

local function fail_event(p, kind, lines, view)
    local got = p.got and move_name(p.got) or nil
    if got then lines[#lines + 1] = tr("Came out instead: ", "No lugar saiu: ") .. got .. "." end
    local ev = push_event({ type = "fail", kind = kind, what = p.what, boom_combo = p.kind == "SB" and in_combo(p), title = string.upper(p.what) .. tr(" DID NOT COME OUT", " NÃO SAIU"), lines = lines, view = view })
    core.last_fail = { i = p.i, ev = ev, what = p.what }
    core.last_rel[p.kind] = p.rel and p.rel.i or nil
end

local function charge_event(p, dir)
    local lines, hint = explain_short(p.c, p.rel, p.what, dir)
    return fail_event(p, "charge", lines, { head = tr("Not enough charge", "Faltou charge"), amount = fr(p.c.ok - p.rel.val), hint = hint, keys = command(p, 1) })
end

local function resolve_fail(p)
    local c, rel = p.c, p.rel
    if p.kind == "SA" then
        local need = p.need
        if p.super < need then
            return fail_event(p, "no_meter", { string.format(tr("Not enough meter: %s needs %d and you had %.1f.", "Faltou barra: o %s pede %d e você tinha %.1f."), p.what, need // 10000, p.super // 1000 / 10) },
                { head = tr("Not enough meter", "Faltou barra"), keys = command(p), hint = string.format(need > 10000 and tr("%s costs %d bars.", "O %s custa %d barras.") or tr("%s costs %d bar.", "O %s custa %d barra."), p.what, need // 10000),
                  amount = (string.format("%.1f", p.super // 1000 / 10):gsub("%.", tr(".", ","))) })
        elseif rel.val < c.ok then
            return charge_event(p, tr("back", "trás"))
        elseif p.since > c.max then
            return fail_event(p, "slow", {
                string.format(tr("Motion too slow: %s between letting go of the charge and pressing.", "Movimento lento: %s entre soltar o charge e apertar."), fr(p.since)),
                string.format(tr("The window is about %s. Do forward, back, forward faster.", "A janela é de cerca de %s. Faça frente, trás, frente mais rápido."), fr(c.max)) }, { head = tr("Motion too slow", "Comando lento"), amount = fr(p.since - c.max), keys = command(p, 2, 4),
                hint = tr("Do forward, back, forward faster.", "Faça frente, trás, frente mais rápido.") })
        end
        return fail_event(p, "busy", { tr("Charge and timing were right.", "Charge e tempo estavam certos."), tr("The previous move could not be canceled at that moment.", "O golpe anterior não podia ser cancelado nesse momento.") }, { head = tr("Did not cancel", "Não cancelou"), keys = command(p, 5),
            hint = tr("The previous move could not cancel then.", "O golpe anterior não podia cancelar.") })
    end

    local boom = p.kind == "SB"
    local dir = boom and tr("back", "trás") or tr("down", "baixo")
    local go  = boom and tr("forward", "frente") or tr("up", "cima")
    local btn = boom and tr("punch", "soco") or tr("kick", "chute")
    if p.early then
        return fail_event(p, "button_early", {
            string.format(tr("You pressed %s %s before going %s.", "Você apertou o %s %s antes de ir para %s."), btn, fr(p.early), go),
            string.format(tr("First %s, then %s (or both together).", "Primeiro %s, depois o %s (ou os dois juntos)."), go, btn) }, { head = boom and tr("Punched early", "Soco adiantado") or tr("Kicked early", "Chute adiantado"), amount = fr(p.early), keys = command(p, 3),
                hint = string.format(tr("First %s, then %s.", "Primeiro %s, depois o %s."), go, btn) })
    end
    if rel.val < c.ok then
        return charge_event(p, dir)
    end
    if boom and p.d == "3" and p.since <= c.max then
        return fail_event(p, "diagonal", {
            string.format(tr("The charge was full and the punch was in time (%s of %df).", "O charge estava cheio e o soco entrou a tempo (%s de %df)."), fr(p.since), c.max),
            tr("But down was still held (3). Let go of down and go to pure forward (6) before the punch.", "Mas baixo ainda estava segurado (3). Solte baixo e vá para frente pura (6) antes do soco.") }, { head = tr("Down still held", "Baixo ainda segurado"), keys = command(p, 2, 2, "3"),
                hint = tr("Let go of down before the punch.", "Solte baixo antes do soco.") })
    end
    if p.since > c.max then
        return fail_event(p, "window", {
            string.format(tr("The charge was full, but %s passed between letting go and pressing.", "O charge estava cheio, mas passaram %s entre soltar e apertar."), fr(p.since)),
            string.format(tr("The window is %s. Press %s together with %s.", "A janela é de %s. Aperte o %s junto com %s."), fr(c.max), btn, go) }, { head = boom and tr("Punched late", "Soco atrasado") or tr("Kicked late", "Chute atrasado"), amount = fr(p.since - c.max), keys = command(p, 3),
                hint = string.format(tr("Press %s together with %s.", "Aperte o %s junto com %s."), btn, go) })
    end
    if boom and (p.shots or 0) > 0 then
        return fail_event(p, "projectile", { tr("The command was right, but you already had a projectile on screen.", "Comando certo, mas já havia um projétil seu na tela."), tr("The limit is one Sonic Boom at a time.", "O limite é um Sonic Boom por vez.") }, { head = tr("Boom already on screen", "Já tem Boom na tela"), keys = command(p),
                hint = tr("Wait for it to disappear.", "Espere ele sumir.") })
    end
    local pa = p.during
    if pa and is_normal(pa) then
        if p.contact and p.contact >= 0 then
            return fail_event(p, "cancel", {
                tr("Charge and command were right.", "Charge e comando estavam certos."),
                string.format(tr("%s did not cancel: the %s came %s after contact. Press closer to the hit.", "O %s não cancelou: o %s entrou %s depois do contato. Aperte mais perto do impacto."), move_name(pa), btn, fr(p.contact)) }, { head = tr("Canceled late", "Cancel atrasado"), keys = command(p, 3), combo = { { text = short(move_name(pa)) } },
                    hint = string.format(tr("Press closer to the hit of %s.", "Aperte mais perto do impacto do %s."), move_name(pa)) })
        end
        return fail_event(p, "whiff", {
            tr("Charge and command were right.", "Charge e comando estavam certos."),
            string.format(tr("%s did not touch the opponent, and it cannot cancel without contact.", "O %s não encostou, e sem contato ele não cancela."), move_name(pa)) }, { head = tr("No contact", "Não encostou"), keys = command(p), combo = with_bad({}, short(move_name(pa))),
                hint = string.format(tr("%s only cancels if it touches.", "O %s só cancela se encostar."), move_name(pa)) })
    end
    return fail_event(p, "busy", {
        tr("Charge and command were right.", "Charge e comando estavam certos."),
        pa and is_attack(pa) and string.format(tr("Guile was still busy with %s when you pressed.", "O Guile ainda estava preso no %s quando você apertou."), move_name(pa))
            or tr("Guile could not act yet when you pressed.", "O Guile ainda não podia agir quando você apertou.") }, { head = tr("Pressed early", "Apertou cedo"), keys = command(p, 3),
            hint = pa and is_attack(pa) and string.format(tr("Guile was still in %s.", "O Guile ainda estava no %s."), move_name(pa))
                or tr("Guile could not act yet.", "O Guile ainda não podia agir.") })
end

local function resolve_ok(p, act)
    core.last_fail = nil
    local boom, od = p.kind == "SB", act == 906 or act == 898 or act == 986 or act == 995
    local lines, perfect = {}, nil
    if p.kind ~= "SA" and not od then
        perfect = (boom and act % 2 == 1 and act >= 901) or
                  (not boom and (act == 981 or act == 983 or act == 985 or act == 990 or act == 992 or act == 994))
    end
    if p.rel and p.rel.val >= p.c.ok then
        lines[1] = p.rel.spare <= 0 and tr("Charge ready at the last moment: no room to spare.", "Charge no limite: sem folga.") or string.format(tr("Charge ready %s before you let go.", "Charge pronto %s antes de soltar."), fr(p.rel.spare))
    end
    if perfect == false and p.gap then
        lines[#lines + 1] = string.format(tr("Not the perfect one: %s between %s and the %s. Try 2f or less.", "Não foi o perfeito: %s entre %s e o %s. Tente até 2f."), fr(p.gap), boom and tr("forward", "frente") or tr("up", "cima"), boom and tr("punch", "soco") or tr("kick", "chute"))
    end
    local view = { head = p.what .. (perfect and tr(" perfect", " perfeito") or tr(" came out", " saiu")), good = perfect == true, hint = lines[1] }
    if perfect == false and p.gap then
        view.amount = fr(p.gap)
        local go, btn = boom and tr("forward", "frente") or tr("up", "cima"), boom and tr("punch", "soco") or tr("kick", "chute")
        view.hint = p.gap > 2 and string.format(tr("For the perfect one, press within 2f of %s.", "Para o perfeito, aperte até 2f depois de %s."), go)
            or string.format(tr("Press %s together with %s.", "Aperte o %s junto com %s."), btn, go)
    end
    local boom_combo = boom and not od and in_combo(p)
    if boom_combo and cfg.focus == 2 and not perfect then      -- in this mode it is a mistake
        view.head = tr("Not perfect", "Não foi perfeito")
        if p.gap and p.gap > 2 then view.hint = string.format(tr("Punch came %s after forward. Try 2f.", "O soco veio %s depois. Tente até 2f."), fr(p.gap)) end
        view.combo = with_bad(combo_of(core.combo and core.combo.seq or {}, p.i), "Boom")
    end
    push_event({ type = "ok", kind = perfect and "perfect" or "normal", what = p.what, gauge = p.c, view = view, boom_combo = boom_combo,
        title = p.what .. (perfect and tr(" PERFECT", " PERFEITO") or tr(" came out", " saiu")), lines = lines })
end

-- same-strength punch+kick = throw, parry/Drive Rush or Drive Impact
local function is_pair(btn)
    return (btn & 144) == 144 or (btn & 288) == 288 or (btn & 576) == 576
end

-- First frame of the current hold of a direction (field of the history)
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
    base.quiet = in_range(f.act, 700, 725)     -- mashing during a throw is not an attempt
    base.contact = (core.last_contact > 0 and valid(core.last_contact) and core.acts[#core.acts]
        and core.last_contact >= core.acts[#core.acts].start) and (i - core.last_contact) or nil

    -- Super: charge, forward, back, forward + button
    local rel = core.sb_big
    if rel and i - rel.i <= 40 and core.last_rel.SA ~= rel.i then
        local function back_to(q, field)      -- start of the 'field' stretch that ends near q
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
        -- button before the direction: wait up to 3f to see if the direction comes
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

-- Dropped combos (the opponent recovered standing or crouching)
local function seq_text(list, before)
    local t = {}
    for _, m in ipairs(list) do if m.start < before then t[#t + 1] = m.name end end
    local extra = #t > 6
    while #t > 6 do table.remove(t, 1) end
    return (extra and "... > " or "") .. table.concat(t, " > ")
end

local function dir_name(d)
    local names = {
        ["1"] = tr("down-back (1)", "baixo-trás (1)"),   ["2"] = tr("down (2)", "baixo (2)"),
        ["3"] = tr("down-forward (3)", "baixo-frente (3)"), ["4"] = tr("back (4)", "trás (4)"),
        ["5"] = tr("neutral (5)", "neutro (5)"),         ["6"] = tr("forward (6)", "frente (6)"),
        ["7"] = tr("up-back (7)", "cima-trás (7)"),      ["8"] = tr("up (8)", "cima (8)"),
        ["9"] = tr("up-forward (9)", "cima-frente (9)"),
    }
    return names[d] or d
end
local function open_drop()
    local c = core.combo
    core.drop = { r = core.i, seq = c and c.seq or {}, last_hit = c and c.last_hit or core.i }
end

local function free_frame(a)       -- first frame in which Guile can act after move 'a'
    return a.free or a.finish or core.i
end

local function step_drop(f)
    local d, i = core.drop, core.i
    if not d then return end
    local lf = core.last_fail
    if lf and lf.i >= d.last_hit - 25 and not lf.ev.merged then
        lf.ev.merged = true
        lf.ev.title = tr("COMBO DROPPED: ", "COMBO CAIU: ") .. seq_text(d.seq, lf.i) .. " > (" .. lf.what .. ")"
        table.insert(lf.ev.lines, 1, string.format(tr("The %s did not come out.", "O %s não saiu."), lf.what))
        local v, before = lf.ev.view, combo_of(d.seq, lf.i)
        if v.combo and v.combo[1].bad and #before > 0 then before[#before].bad = true end
        v.combo = #before > 0 and before or v.combo
        lf.ev.clock = os.clock()
        if lf.what == "Sonic Boom" then
            lf.ev.boom_combo = true
            count(lf.ev)
        end
        log_dirty = os.clock()
        core.drop = nil
        return
    end
    if core.pend then return end

    -- Contact found: measure how late it was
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
        local view = { head = tr("Link too late", "Link atrasado"), amount = fr(late), combo = with_bad(combo_of(d.seq, cur.start), short(move_name(cur.id))) }
        local lines = { string.format(tr("%s connected %s late.", "O %s encostou %s tarde."), move_name(cur.id), fr(late)) }
        if is_boom(cur.id) and not (before and is_normal(before.id) and cur.start - d.last_hit <= 30) then return end
        if before then
            local delay = math.max(0, cur.start - free_frame(before))
            if is_boom(cur.id) then
                lines[2] = string.format(tr("It started %s after %s recovered. The Boom has to travel: get closer or cancel earlier.", "Ele começou %s depois que o %s liberou. O Boom viaja: chegue mais perto ou cancele antes."), fr(delay), move_name(before.id))
                view.hint = tr("Get closer or cancel earlier.", "Chegue mais perto ou cancele antes.")
            elseif delay >= late then
                lines[2] = string.format(tr("You waited %s after %s ended. Press %s earlier.", "Você esperou %s depois que o %s acabou. Aperte %s antes."), fr(delay), move_name(before.id), fr(late))
                view.hint = string.format(tr("Press %s sooner.", "Aperte %s mais cedo."), move_name(cur.id))
            elseif delay > 0 then
                lines[2] = string.format(tr("You waited %s, but even with perfect timing you would be %s short: this link needs a counter hit, Drive Rush or a faster move.", "Você esperou %s, mas mesmo no tempo perfeito faltariam %s: esse link pede counter hit, Drive Rush ou um golpe mais rápido."), fr(delay), fr(late - delay))
                view.head, view.amount = tr("Move too slow", "Golpe lento demais"), fr(late - delay)
            else
                lines[2] = tr("Your timing was right. This link needs a counter hit, Drive Rush or a faster move.", "Você apertou no tempo certo. Esse link pede counter hit, Drive Rush ou um golpe mais rápido.")
                view.head = tr("Move too slow", "Golpe lento demais")
            end
            view.hint = view.hint or tr("Use a faster move or Drive Rush.", "Use um golpe mais rápido ou Drive Rush.")
        end
        push_event({ type = "drop", kind = "late", title = tr("COMBO DROPPED: ", "COMBO CAIU: ") .. seq_text(d.seq, cur.start) .. " > " .. move_name(cur.id), lines = lines, view = view,
            boom_combo = is_boom(cur.id), again = is_boom(cur.id) })
        return
    end

    if i - d.r < 14 then return end
    core.drop = nil
    -- No contact: did a move miss, or was the button pressed too early?
    local cur
    for n = #core.acts, 1, -1 do
        local a = core.acts[n]
        if a.start <= d.last_hit then break end
        if is_normal(a.id) then cur = a end
    end
    if cur then
        if cur.main and cur.main > 0 and cur.start + cur.main <= d.r - 1 then
            push_event({ type = "drop", kind = "range", view = { head = tr("Too far", "Longe demais"), hint = tr("Get closer or use a longer move.", "Chegue mais perto ou use golpe mais longo."),
                    combo = with_bad(combo_of(d.seq, cur.start), short(move_name(cur.id))) }, title = tr("COMBO DROPPED: ", "COMBO CAIU: ") .. seq_text(d.seq, cur.start) .. " > " .. move_name(cur.id),
                lines = { string.format(tr("%s came out in time but did not reach.", "O %s saiu a tempo, mas não alcançou."), move_name(cur.id)), tr("You were too far away: get closer or use a longer move.", "Você estava longe: chegue mais perto ou troque por um golpe mais longo.") } })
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
                    if out and out.start >= q then return end      -- it came out, it just did not hit
                    if not r.consumed and r.val >= c.ok and since >= 1 and since <= c.max then
                        local what, btn = n == 1 and "Sonic Boom" or "Flash Kick", n == 1 and tr("punch", "soco") or tr("kick", "chute")
                        push_event({ type = "drop", kind = "no_direction", boom_combo = n == 1, view = { head = tr("Wrong direction", "Direção errada"), combo = combo_of(d.seq, i),
                                keys = command({ kind = n == 1 and "SB" or "FK" }, 2, 2, h.d),
                                hint = string.format(tr("Be on %s when you press %s.", "Esteja em %s na hora do %s."), n == 1 and tr("forward", "frente") or tr("up", "cima"), btn) }, title = tr("COMBO DROPPED: ", "COMBO CAIU: ") .. seq_text(d.seq, i) .. " > (" .. what .. ")",
                            lines = { string.format(tr("The %s did not come out. The charge was full and the %s was in time (%s of %df).", "O %s não saiu. O charge estava cheio e o %s entrou a tempo (%s de %df)."), what, btn, fr(since), c.max),
                                      string.format(tr("But the direction was %s. %s needs %s when you press the %s.", "Mas a direção era %s. O %s pede %s na hora do %s."), dir_name(h.d), what, dir_name(n == 1 and "6" or "8"), btn) } })
                        return
                    end
                end
            end
        end
        if h and g then
            local edge = h.btn & ~g.btn & (P_MASK | K_MASK)
            local left = h.mg - h.af
            if edge ~= 0 and is_attack(h.act) and h.hs == 0 and left > 4 and left < 25 then
                push_event({ type = "drop", kind = "early", view = { head = tr("Pressed early", "Apertou cedo"), amount = fr(math.floor(left - 4)),
                        combo = with_bad(combo_of(d.seq, i), button_name(edge)), hint = string.format(tr("%s was not over yet.", "O %s ainda não tinha acabado."), move_name(h.act)) }, title = tr("COMBO DROPPED: ", "COMBO CAIU: ") .. seq_text(d.seq, i),
                    lines = { string.format(tr("You pressed too early: there were still %s until %s ended.", "Você apertou cedo: ainda faltavam %s para o %s acabar."), fr(math.floor(left)), move_name(h.act)),
                              string.format(tr("The game only remembers the button for 4f. Press %s later.", "O jogo só guarda o botão por 4f. Aperte %s depois."), fr(math.floor(left - 4))) } })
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

    -- contact: a new hit or a new block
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

    if on_ready and pr then            -- stay silent on the first frame after a reset
        local b, k = core.sb.just_ready, core.fk.just_ready
        if b or k then on_ready(b, k, f.cc > 0) end
    end
    core.prev = f
end

-- ---------------------------------------------------------------------------
-- READING THE GAME
-- Rules that keep the game stable, also on old REFramework builds:
--   * only READ fields; the single request made to the game is to play a sound
--   * no sdk.hook
--   * keep no game objects between frames (only the charge counters)
--   * wait until the fight is running steadily before reading the characters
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

-- the game's fixed-point number (16.16)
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

local ALLOWED = { [2] = true, [6] = true, [10] = true, [24] = true }  -- training, guide/trials, World Tour training, replay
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

-- Finds which charge entries belong to Sonic Boom, Flash Kick and Super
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
            dump[#dump + 1] = { id = id, ok = item.ok, window = item.max, key = item.flags or -1 }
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
    for _, it in pairs(list) do   -- fallback: 12f = Flash Kick, 10f = Sonic Boom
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
    once("first startup read")
    local ok, m = pcall(f_main)
    return ok and num(m) or nil
end
count_shots = function()
    once("first projectile count")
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
    -- pl_sw_new is already relative to the side (8 = back, 4 = forward);
    -- pl_input_new is absolute (4 = left, 8 = right), so convert it
    local a, b = abs_in & 12, rel_in & 12
    if right and (a == 4 or a == 8) then a = 12 - a end
    -- check against the charge itself: while it grows, back is being held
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
    -- if the direct read never moves, fall back to the text form
    if not use_text then
        game.af_max = math.max(game.af_max or 0, af_n)
        game.af_seen = (game.af_seen or 0) + 1
        if game.af_seen == 200 then
            use_text = game.af_max <= 0
            diag.action_frame = { max = game.af_max, uses_text = use_text }
            diag.direction = { relative = dir_score.rel, absolute = dir_score.abs }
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
-- CRASH RECORDER: if the game closes, the last step stays on disk
-- ---------------------------------------------------------------------------
local trace = { version = VERSION, starting = false, step = "loaded", seconds = 0 }
local start_crashed, sound_crashed = false, false
do
    local ok, old = pcall(json.load_file, TRACE_FILE)
    if ok and type(old) == "table" then
        pcall(json.dump_file, TRACE_OLD_FILE, old)
        if old.starting == true and old.version == VERSION then   -- closed while the mod was starting: do not retry alone
            start_crashed = true
            cfg.enabled = false
            save_cfg()
        end
        if old.testing_sound == true then    -- closed right after the first sound: turn the sound off
            sound_crashed = true
            cfg.sound = false
            save_cfg()
        end
    end
end
local trace_next, start_left, start_until = 0, 0, nil
local function write_trace(step)
    trace.step = step or trace.step
    trace.seconds = math.floor(os.clock())
    trace.frame, trace.mode, trace.active = core.i, game.mode, game.active
    trace.window = cfg.window
    trace.direction = dir_score.rel .. "/" .. dir_score.abs
    pcall(json.dump_file, TRACE_FILE, trace)
end
-- saves a note before doing something for the first time in the session
local done_once = {}
once = function(name)
    if done_once[name] then return end
    done_once[name] = true
    write_trace("before: " .. name)
end
-- during the first frames saves each step before running it
local function step(name)
    if start_left > 0 then write_trace(name) end
end

-- ---------------------------------------------------------------------------
-- SOUND: uses the game's own effects. The request goes to a queue and plays
-- once, outside the fight reading. The game functions are only called when
-- they have the expected signature.
-- (Playback steps learned from alphazolam's MMDK, MIT license.)
-- ---------------------------------------------------------------------------
local SFX = {                        -- { id, English, Portuguese }
    { 297,   "Default", "Padrão" },
    { 18203, "Perfect Sonic Boom shine", "Brilho do Boom perfeito" },
    { 18212, "Perfect Flash Kick shine", "Brilho do Flash Kick perfeito" },
    { 400,   "Light attack", "Golpe leve" },
    { 402,   "Heavy attack", "Golpe forte" },
    { 320,   "Knockdown impact", "Impacto de queda" },
    { 18200, "Sonic Boom", "Sonic Boom" },
}
local snd = { queue = nil, map = nil, ids = {}, pick = 1, status = nil, clear_at = nil, fails = 0, off = false }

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
    diag.sound.functions = found
    diag.sound.signature_ok = (create ~= nil and trigger ~= nil)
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
    if not create or not trigger then error(tr("the game's sound functions have a different signature", "as funções de som do jogo têm outro formato"), 0) end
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
    diag_dirty = true
end

local function play_now(what)      -- "boom", "flash" or a sound id
    if not snd.map or player_object(game.idx):get_address() ~= snd.addr then sound_setup(game.idx) end
    local id = what == "boom" and cfg.sfx_boom or what == "flash" and cfg.sfx_fk or what
    local trig = snd.map[id]
    local info = trig and snd.index[trig]
    if not info and type(what) == "string" then      -- sound missing in this game version: use another one
        for _, s in ipairs(SFX) do
            trig = snd.map[s[1]]
            info = trig and snd.index[trig]
            if info then id = s[1]; break end
        end
    end
    if not info then error(string.format(tr("sound %s does not exist here", "o som %s não existe aqui"), tostring(id)), 0) end
    local req = snd.create:call(snd.box, info.n, snd.obj, snd.obj, info.hash, false, false, 0, 0, nil, nil)
    if req == nil then error(tr("the game did not create the sound request", "o jogo não criou o pedido de som"), 0) end
    req:add_ref()
    req["<Container>k__BackingField"] = snd.box
    snd.trigger:call(snd.box, req)
    return id
end

local function pump_sound()
    local now = os.clock()
    if snd.clear_at and now >= snd.clear_at then
        snd.clear_at, trace.testing_sound = nil, false
        write_trace("stable")
    end
    local id = snd.queue
    if not id or not game.active or not game.charges then return end
    snd.queue = nil
    if snd.off then return end
    if not snd.tested then               -- first sound of the session: mark it, unmark 3 s later
        snd.tested, trace.testing_sound, snd.clear_at = true, true, now + 3
        write_trace("playing the first sound")
    end
    local ok, err = pcall(play_now, id)
    if ok then
        snd.fails, snd.status = 0, tr("played sound ", "tocou o som ") .. tostring(err)
        diag.sound.played = (diag.sound.played or 0) + 1
    else
        snd.map, snd.fails, snd.status = nil, snd.fails + 1, tr("did not play: ", "não tocou: ") .. tostring(err)
        if snd.fails >= 3 then snd.off = true end
        note_error("sound", err)
    end
end

local function game_sound(id)       -- "boom", "flash" or a sound id
    snd.queue = id
    if not game.active then snd.status = tr("enter Training with Guile to hear it", "entre no treino com o Guile para ouvir") end
end

on_ready = function(boom, fk, in_combo)
    if not cfg.sound or (cfg.sound_combo and not in_combo) then return end
    if boom and cfg.sound_boom then game_sound("boom")
    elseif fk and cfg.sound_fk and cfg.focus ~= 2 then game_sound("flash") end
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
        write_trace("outside training")
    end
    game.timer, game.steady = nil, 0
    if trace.starting then
        trace.starting, start_left, start_until = false, 0, nil
        write_trace()
    end
end

local function flush_log(force)
    if not log_dirty then return end
    if not force and (os.clock() - log_dirty < 0.5 or (core.prev and core.prev.cc > 0)) then return end
    log_dirty = nil
    local out = {}
    for n, e in ipairs(events) do
        out[n] = { i = e.i, type = e.type, reason = e.kind, title = e.title, text = e.lines, frames = e.type ~= "ok" and e.frames or nil }
    end
    pcall(json.dump_file, LOG_FILE, { version = VERSION, format = "frame|direction|buttons|action/frame|boom|flash|combo|hitstun|hitstop", events = out })
end

local function read_pause() return singleton("app.PauseManager"):get_field("_CurrentPauseTypeBit") end
local function read_timer() return battle("Game").stage_timer end

-- TRAINING RESET: clears the explanations and restarts the analysis.
-- Checks several signals, because one alone could miss a reset.
local cards_after = 0                    -- only show explanations created after this time
local reset_seen = { timer = 0, request = 0, jump = 0, cut = 0 }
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
    -- jump: in a real match nobody moved more than 0.6 in one frame
    local limit = 1.0 + 0.6 * math.max(0, jump - 1)
    if math.abs(f.x - pr.x) > limit or math.abs(f.ox - pr.ox) > limit then return "jump" end
    -- cut: a move or hitstun interrupted midway, with both players idle right after
    local cut_me  = is_attack(pr.act) and pr.mg > 0 and pr.af < pr.mg - 3 and f.act <= 4
    local cut_op  = pr.ohs > 3 and f.ohs == 0 and f.act <= 4
    if (cut_me or cut_op) and idle_op() then return "cut" end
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
        if asked and not game.asked then on_reset("request") end
        game.asked = asked
    end

    -- start only after 1.5 s of steady fight (avoids reading while loading)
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
        return                                      -- fight frozen: do not count the frame
    end
    local jump = game.timer and (t - game.timer) or 1
    game.timer, game.paused = t, false
    if jump < 0 or jump > 4 then                    -- position reset / new round
        on_reset("timer")
        game.charges = nil
        game.steady = 0
        return
    end
    game.steady = (game.steady or 0) + 1
    if game.steady < (game.active and 10 or 90) then return end

    if not game.active then
        start_left, start_until = 4, os.clock() + 6
        trace.starting = true
        cards_after = os.clock()          -- nothing left from an earlier session
        write_trace("reading the characters")
    end
    local sPlayer = battle("Player")
    if not sPlayer or not sPlayer.mcPlayer or not sPlayer.mcPlayer[0] or not sPlayer.mcPlayer[0].mpActParam then return deactivate() end
    local idx = find_guile(sPlayer)
    if not idx then
        trace.step = "no Guile in the fight"
        return deactivate()
    end
    if game.idx ~= idx or not game.active then
        reset_core()
        game.idx, game.active, game.charges = idx, true, nil
    end

    game.charge_wait = game.charge_wait - 1
    if game.charge_wait <= 0 or not game.charges then
        game.charge_wait = 60
        step("reading the charges")
        game.charges = read_charges(idx)
    end
    step("reading the frame")
    local f = read_frame(sPlayer, idx)
    local why = find_reset(f, core.prev, jump)
    if why then on_reset(why) end
    step("analyzing")
    feed(f)
    step("drawing")
    if start_left > 0 then start_left = start_left - 1 end
end

local function housekeeping()
    local now = os.clock()
    if cfg_dirty_at and now - cfg_dirty_at > 0.7 then cfg_dirty_at = nil; save_cfg() end
    flush_log(false)
    if start_until and now >= start_until then
        start_until, trace.starting = nil, false
        write_trace("stable")
    elseif game.active and now >= trace_next then
        trace_next = now + 5
        write_trace(not start_until and "stable" or nil)
    end
end

-- ---------------------------------------------------------------------------
-- DRAWING
-- ---------------------------------------------------------------------------
local function rgb(hex, a) return ((a or 255) << 24) | ((hex & 0xFF) << 16) | (hex & 0xFF00) | (hex >> 16) end
-- Dark and neutral. Only two colors have a meaning: green = good, red = mistake.
local C = {
    panel = rgb(0x0F1115, 238), track = rgb(0x2C3037), fill = rgb(0xAEB5BF), hint = rgb(0xCDD2D9),
    text = rgb(0xF4F5F7), soft = rgb(0x979EA9), good = rgb(0x4ADE80), bad = rgb(0xFF6257),
}
local ACCENTS = { ["á"]="a",["à"]="a",["ã"]="a",["â"]="a",["é"]="e",["ê"]="e",["í"]="i",["ó"]="o",["õ"]="o",["ô"]="o",["ú"]="u",["ç"]="c",
    ["Á"]="A",["À"]="A",["Ã"]="A",["Â"]="A",["É"]="E",["Ê"]="E",["Í"]="I",["Ó"]="O",["Õ"]="O",["Ô"]="O",["Ú"]="U",["Ç"]="C" }
local function tx(s)
    if not cfg.no_accents then return s end
    return (s:gsub("[\xC3][\x80-\xBF]", ACCENTS))
end

-- FONTS: on old REFramework builds a font loaded without a glyph range brings the
-- whole Chinese, Japanese and Korean sets. Two or three of those go over the
-- DirectX 12 texture limit (16384) and the game closes. So:
--   * only Latin letters
--   * loaded here, when the script opens, never during the fight
-- New builds ignore the range and only add the letters that are used.
local LATIN = { 0x0020, 0x007E, 0x00C0, 0x00FF, 0 }
local F = { head = { base = 25 }, body = { base = 19 }, label = { base = 18 } }
local has_size_api = imgui.push_font_size ~= nil
local U = 1                         -- size of one design pixel (1 = 1080p)
local widths = {}
local function set_unit(h)
    local u = math.max(0.6, math.min(3, h / 1080 * cfg.scale))
    if u == U and F.head.px then return end
    U, widths = u, {}
    for _, f in pairs(F) do f.px = math.floor(f.base * u + 0.5) end
end
do
    local h = cfg.screen_h
    if h < 600 then
        local ok, ds = pcall(imgui.get_display_size)
        h = ok and ds and ds.y or 0
    end
    set_unit(h >= 600 and h or 1080)
    for _, name in ipairs({ "head", "body", "label" }) do
        local ok, id = pcall(imgui.load_font, nil, F[name].px, LATIN)
        if ok then F[name].id = id else note_error("font", id) end
    end
end
local function push(f)
    if not f.id then return false end
    if has_size_api then return (pcall(imgui.push_font, f.id, f.px)) end
    return (pcall(imgui.push_font, f.id))
end
local function width(f, s)
    local key = f.base .. s
    if not widths[key] then
        local on = push(f)
        local ok, size = pcall(imgui.calc_text_size, s)
        if on then imgui.pop_font() end
        widths[key] = ok and size.x or 0
    end
    return widths[key]
end
-- cy: middle of the line. right: x is the right edge
local function put(f, s, x, cy, color, right)
    if right then x = x - width(f, s) end
    local on = push(f)
    local ok, err = pcall(draw.text, s, math.floor(x + 0.5), math.floor(cy - f.px / 2 + 0.5), color)
    if on then imgui.pop_font() end
    if not ok then error(err, 0) end
end
local function wrap(f, s, max)
    local out, line = {}, ""
    for w in s:gmatch("%S+") do
        local try = line == "" and w or (line .. " " .. w)
        if line ~= "" and width(f, try) > max then out[#out + 1] = line; line = w else line = try end
    end
    if line ~= "" then out[#out + 1] = line end
    return out
end

-- Shapes. The draw list gives round and smooth edges; without it, plain rectangles.
local list
local function box(x, y, w, h, color, round)
    if w <= 0 then return end
    if list then list:add_rect_filled({ x, y }, { x + w, y + h }, color, round or 0, 0)
    else draw.filled_rect(x, y, w, h, color) end
end
local ANGLE = { ["6"] = 0, ["3"] = 45, ["2"] = 90, ["1"] = 135, ["4"] = 180, ["7"] = 225, ["8"] = 270, ["9"] = 315 }
local function arrow(cx, cy, r, dir, color)
    local a = math.rad(ANGLE[dir])
    local co, si = math.cos(a) * r, math.sin(a) * r
    local function quad(...)
        local p = { ... }
        local q = {}
        for n = 1, 8, 2 do q[n], q[n + 1] = cx + p[n] * co - p[n + 1] * si, cy + p[n] * si + p[n + 1] * co end
        draw.filled_quad(q[1], q[2], q[3], q[4], q[5], q[6], q[7], q[8], color)
    end
    quad(-1, -0.17, 0.2, -0.17, 0.2, 0.17, -1, 0.17)
    quad(0.1, -0.72, 1, 0, 1, 0, 0.1, 0.72)
end

-- One panel, three columns: name, bar, state. Everything lines up with them.
local WIDTH, PAD, ROW, BAR_X, STATE_W = 380, 16, 28, 100, 66

local function draw_row(label, x, y, color)
    put(F.label, tx(label), x + PAD * U, y + ROW * U / 2, color)
    return x + (PAD + BAR_X) * U, (WIDTH - PAD * 2 - BAR_X - STATE_W) * U, y + ROW * U / 2, x + (WIDTH - PAD) * U
end
local function draw_gauge(label, c, x, y)
    local left, ready = window_left(c), c.cur >= c.ok
    local part, color, state, state_color = math.min(1, c.cur / c.ok), C.fill, c.cur > 0 and tostring(c.cur) or nil, C.soft
    if left > 0 then part, color, state, state_color = left / c.max, C.good, fr(left), C.good
    elseif ready then color, state, state_color = C.good, tr("Ready", "Pronto"), C.good end
    -- a special that worked is confirmed here for a moment, next to its own bar
    for _, e in ipairs(events) do
        if os.clock() - e.clock > 1.5 then break end
        if e.gauge == c and e.good ~= nil and cfg.show_success and not ready and left == 0 then
            state, state_color = e.kind == "perfect" and tr("Perfect", "Perfeito") or tr("Done", "Saiu"), e.kind == "perfect" and C.good or C.text
            break
        end
    end
    local bx, bw, cy, right = draw_row(label, x, y, (ready or left > 0) and C.text or C.soft)
    box(bx, cy - 4 * U, bw, 8 * U, C.track, 4 * U)
    if part > 0 then box(bx, cy - 4 * U, math.max(8 * U, bw * part), 8 * U, color, 4 * U) end
    if state then put(F.label, tx(state), right, cy, state_color, true) end
end
local function draw_score(x, y)
    local bx, bw, cy, right = draw_row(tr("Last 10", "Últimas 10"), x, y, C.soft)
    local d, good = 8 * U, 0
    for n = 1, 10 do
        local v = score[n]
        if v then good = good + 1 end
        box(bx + (bw - d) * (n - 1) / 9, cy - d / 2, d, d, v == nil and C.track or v and C.good or C.bad, d / 2)
    end
    put(F.label, good .. "/" .. #score, right, cy, C.soft, true)
end

local LINE, BETWEEN = 24, 10
local function prepare(e)                       -- the hint is broken into lines only once
    local v = e.view
    if v.unit ~= U or v.plain ~= cfg.no_accents then
        once("first explanation")
        v.unit, v.plain, v.lines = U, cfg.no_accents, wrap(F.body, tx(v.hint or ""), (WIDTH - PAD * 2) * U)
    end
    return (8 + 32 + #v.lines * LINE + ((v.keys or v.combo) and 32 or 0)) * U
end
local function draw_message(e, x, y, older)
    local v, u = e.view, U
    local left, right = x + PAD * u, x + (WIDTH - PAD) * u
    local cy = y + (8 + 16) * u
    put(F.head, tx(v.head), left, cy, v.good and C.good or older and C.soft or C.text)
    if v.amount then put(F.head, v.amount, right, cy, e.good and C.soft or C.bad, true) end
    cy = cy + (16 + LINE / 2) * u
    for _, l in ipairs(v.lines) do put(F.body, l, left, cy, older and C.soft or C.hint); cy = cy + LINE * u end
    if not (v.keys or v.combo) then return end

    -- the moves and the command in one line; only the wrong part has color
    cy = y + (8 + 32 + #v.lines * LINE + 18) * u
    local gap, all = 12 * u, {}
    for _, m in ipairs(v.combo or {}) do all[#all + 1] = { m = m, w = width(F.body, tx(m.text)) } end
    for _, k in ipairs(v.keys or {}) do all[#all + 1] = { m = k, w = ANGLE[k.key] and 16 * u or width(F.body, k.key) } end
    local first, used = #all + 1, 0
    for n = #all, 1, -1 do                       -- when it does not fit, the last moves stay
        if used + all[n].w > right - left then break end
        first, used = n, used + all[n].w + gap
    end
    local at = left
    for n = first, #all do
        local m, color = all[n].m, all[n].m.bad and C.bad or C.soft
        if m.text then put(F.body, tx(m.text), at, cy, color)
        elseif ANGLE[m.key] then arrow(at + 8 * u, cy, 8 * u, m.key, color)
        else put(F.body, m.key == "5" and "N" or m.key, at, cy, color) end
        at = at + all[n].w + gap
    end
end

-- What to explain: the newest mistakes, up to the limit in the options, or the newest
-- success when there is no mistake. They stay until the training reset, so a success
-- never hides a mistake.
local function current_messages()
    local mistakes, success = {}, nil
    for _, e in ipairs(events) do
        if e.clock <= cards_after or (not cfg.keep_cards and os.clock() - e.clock > cfg.card_seconds) then break end
        if e.good == false then
            mistakes[#mistakes + 1] = e
            if #mistakes >= cfg.max_errors then break end
        end
        success = success or (e.good and cfg.show_success and e) or nil
    end
    return #mistakes > 0 and mistakes or { success }
end
local function draw_hud()
    if not game.active or game.paused then return end
    local ds = imgui.get_display_size()
    if not ds or ds.x <= 0 then return end
    if ds.y >= 600 and math.abs(ds.y - cfg.screen_h) > 1 then cfg.screen_h = math.floor(ds.y); cfg_dirty_at = os.clock() end
    if has_size_api then set_unit(ds.y) end        -- old builds keep the size loaded at the start
    local ok, dl = pcall(function() return imgui.get_background_draw_list() end)
    list = ok and dl or nil

    local rows = {}
    if cfg.show_bars then
        rows[1] = function(x, y) draw_gauge("Sonic Boom", core.sb, x, y) end
        if cfg.focus ~= 2 then rows[2] = function(x, y) draw_gauge("Flash Kick", core.fk, x, y) end end
        if cfg.focus ~= 2 and cfg.show_super and game.charges and game.charges.sa then
            rows[3] = function(x, y) draw_gauge("SA1 / SA3", core.sa, x, y) end
        end
    end
    if cfg.show_score then rows[#rows + 1] = draw_score end
    local messages = cfg.show_cards and current_messages() or {}
    if #rows == 0 and #messages == 0 then return end

    local x, y = math.floor(cfg.x * ds.x - WIDTH * U / 2), math.floor(cfg.y * ds.y)
    local heights, extra = {}, 0
    for n, e in ipairs(messages) do
        heights[n] = prepare(e)
        extra = extra + heights[n] + (n > 1 and BETWEEN * U or 0)
    end
    box(x, y, WIDTH * U, (20 + #rows * ROW) * U + extra, C.panel, 10 * U)
    y = y + 10 * U
    for _, row in ipairs(rows) do row(x, y); y = y + ROW * U end
    for n, e in ipairs(messages) do                -- newest first; a thin line separates the older ones
        if n > 1 then
            box(x + PAD * U, y + BETWEEN * U / 2 + 2 * U, (WIDTH - PAD * 2) * U, math.max(1, U), C.track)
            y = y + BETWEEN * U
        end
        draw_message(e, x, y, n > 1)
        y = y + heights[n]
    end
end

-- ---------------------------------------------------------------------------
-- OPTIONS WINDOW (separate from REFramework). F8 opens and closes it at any time.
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
-- Each section closes its own tree even if something fails
local function section(label, fn)
    if imgui.tree_node(tx(label)) then
        local ok, err = pcall(fn)
        imgui.tree_pop()
        if not ok then note_error("window/" .. label, err) end
    end
end
local function pick_sound(label, key)
    local cur, names = nil, {}
    for n, s in ipairs(SFX) do
        names[n] = tx(tr(s[2], s[3]))
        if s[1] == cfg[key] then cur = n end
    end
    if not cur then
        local other = tr("Sound ", "Som ") .. cfg[key]
        for n, id in ipairs(snd.ids) do
            if id == cfg[key] then other = string.format(tr("No. %d on the list", "Nº %d da lista"), n) end
        end
        names[#names + 1] = tx(other)
        cur = #names
    end
    local ch, v = imgui.combo(tx(label), cur, names)
    if ch and SFX[v] and SFX[v][1] ~= cfg[key] then cfg[key] = SFX[v][1]; changed_cfg(); game_sound(cfg[key]) end
end
local function sec_browse()
    if #snd.ids == 0 then imgui.text(tx(tr("Play a sound first to load the list.", "Toque um som primeiro para carregar a lista."))); return end
    local ch, v = imgui.slider_int(tx(tr("Number", "Número")), snd.pick, 1, #snd.ids)
    if ch then snd.pick = math.max(1, math.min(#snd.ids, v)) end
    if imgui.button(tr("< Previous", "< Anterior")) then snd.pick = math.max(1, snd.pick - 1); game_sound(snd.ids[snd.pick]) end
    imgui.same_line()
    if imgui.button(tr("Listen", "Ouvir")) then game_sound(snd.ids[snd.pick]) end
    imgui.same_line()
    if imgui.button(tx(tr("Next >", "Próximo >"))) then snd.pick = math.min(#snd.ids, snd.pick + 1); game_sound(snd.ids[snd.pick]) end
    if imgui.button(tr("Use for Sonic Boom", "Usar no Boom")) then cfg.sfx_boom = snd.ids[snd.pick]; changed_cfg() end
    imgui.same_line()
    if imgui.button(tr("Use for Flash Kick", "Usar no Flash Kick")) then cfg.sfx_fk = snd.ids[snd.pick]; changed_cfg() end
    imgui.text(tx(string.format(tr("Sound %d, %d of %d", "Som %d, %d de %d"), snd.ids[snd.pick], snd.pick, #snd.ids)))
end
local function sec_sound()
    if sound_crashed then
        imgui.text(tx(tr("The game closed right after the first sound last time.", "O jogo fechou logo depois do primeiro som na última vez.")))
        imgui.text(tx(tr("The sound was turned off to be safe.", "Por segurança, o som foi desligado.")))
    end
    if check(tr("Play a sound when ready", "Avisar com som"), "sound") then sound_crashed = false end
    check(tr("Sonic Boom sound", "Som do Sonic Boom"), "sound_boom")
    check(tr("Flash Kick sound", "Som do Flash Kick"), "sound_fk")
    check(tr("Only during a combo", "Tocar só durante combo"), "sound_combo")
    slide(tr("Warn earlier (frames)", "Avisar antes (frames)"), "lead", 0, 15, true)
    if imgui.button(tr("Test Sonic Boom", "Testar Boom")) then game_sound("boom") end
    imgui.same_line()
    if imgui.button(tr("Test Flash Kick", "Testar Flash Kick")) then game_sound("flash") end
    pick_sound("Sonic Boom", "sfx_boom")
    pick_sound("Flash Kick", "sfx_fk")
    section(tr("Browse all sounds", "Ouvir todos os sons"), sec_browse)
    if snd.off then imgui.text(tx(tr("Sound off for this session: it failed 3 times.", "Som desligado nesta sessão: falhou 3 vezes."))) end
    imgui.text(tx(tr("Status: ", "Situação: ") .. (snd.status or tr("not played yet", "ainda não tocou"))))
end
local function sec_screen()
    check(tr("Charge bars", "Barras de charge"), "show_bars")
    check(tr("Super bar", "Barra dos supers"), "show_super")
    check(tr("Explanations", "Explicações"), "show_cards")
    slide(tr("Mistakes at once (most)", "Erros ao mesmo tempo (máximo)"), "max_errors", 1, 4, true)
    check(tr("Show successes too", "Mostrar também os acertos"), "show_success")
    check(tr("Last 10 attempts", "Últimas 10 tentativas"), "show_score")
    imgui.same_line()
    if imgui.button(tr("Restart count", "Zerar")) then score = {} end
    check(tr("Keep explanations until reset", "Manter as explicações até reiniciar"), "keep_cards")
    if not cfg.keep_cards then slide(tr("Time on screen (s)", "Tempo na tela (s)"), "card_seconds", 2, 30, true) end
    if imgui.button(tr("Clear the screen now", "Limpar a tela agora")) then cards_after = os.clock() end
    slide(tr("Position X", "Posição X"), "x", 0.15, 0.85)
    slide(tr("Position Y", "Posição Y"), "y", 0.0, 0.9)
    slide(tr("Size", "Tamanho"), "scale", 0.6, 2.0)
    if not has_size_api then imgui.text(tx(tr("The size changes the next time the game opens.", "O tamanho muda na próxima vez que o jogo abrir."))) end
    check(tr("No accents", "Sem acentos"), "no_accents")
end
local function sec_errors()
    for _, e in ipairs(diag.errors) do imgui.text((e:gsub("%%", ""))) end
end

-- Same colors as the HUD. The numbers follow the ImGui color list, which is the same up
-- to 18 in every version; from there on neighbors have close colors on purpose.
local THEME = {
    [0] = 0xF4F5F7, [2] = 0x0F1115, [4] = 0x16191E, [5] = 0x2C3037, [7] = 0x22262C, [8] = 0x2C3037, [9] = 0x363B43,
    [10] = 0x16191E, [11] = 0x22262C, [12] = 0x16191E, [18] = 0x4ADE80, [19] = 0x979EA9, [20] = 0x979EA9, [21] = 0x2C3037,
    [22] = 0x3D434C, [23] = 0x3D434C, [24] = 0x22262C, [25] = 0x2C3037, [26] = 0x2C3037,
}
local function push_theme()
    local n = 0
    for id, hex in pairs(THEME) do
        local ok = pcall(imgui.push_style_color, id, Vector4f.new((hex >> 16) / 255, ((hex >> 8) & 255) / 255, (hex & 255) / 255, 0.97))
        if ok then n = n + 1 end
    end
    return n
end
local function window_body()
    imgui.set_next_window_pos(Vector2f.new(60, 140), 4, Vector2f.new(0, 0))   -- 4 = first use only
    imgui.set_next_window_size(Vector2f.new(460, 480), 4)
    local open = imgui.begin_window("Guile Charge Coach", true, 0)
    local ok, err = pcall(function()
        local lch, lv = imgui.combo("Language / Idioma", cfg.lang, { "English", tx("Português") })
        if lch then cfg.lang = lv; snd.status = nil; cards_after = os.clock(); changed_cfg() end
        if check(tr("Mod on", "Mod ligado"), "enabled") then start_crashed = false end
        if start_crashed then
            imgui.text(tx(tr("The game closed while the mod was starting last time.", "O jogo fechou enquanto o mod iniciava na última vez.")))
            imgui.text(tx(tr("The mod was turned off to be safe. Tick the box above to try again.", "Por segurança ele ficou desligado. Marque acima para tentar de novo.")))
        end
        imgui.text(tx(game.active and (tr("Reading Guile on P", "Lendo o Guile do P") .. (game.idx + 1)) or tr("Idle: open Training, Trials or a Replay with Guile", "Parado: abra o treino, os trials ou um replay com o Guile")))
        local ch, v = imgui.combo(tr("Side", "Lado"), cfg.side, { tx(tr("Automatic", "Automático")), "P1", "P2" })
        if ch then cfg.side = v; changed_cfg() end
        local mch, mode = imgui.combo(tr("Practice", "Treinar"), cfg.focus, { tx(tr("Everything", "Tudo")), tx(tr("Only perfect Booms in combos", "Só Boom perfeito em combo")) })
        if mch and mode ~= cfg.focus then
            cfg.focus, score, cards_after = mode, {}, os.clock()
            changed_cfg()
        end
        section(tr("Sound", "Som"), sec_sound)
        section(tr("Screen", "Tela"), sec_screen)
        if #diag.errors > 0 then section(tr("Errors", "Erros"), sec_errors) end
        imgui.text(tx(tr("F8 opens and closes this window.", "F8 abre e fecha esta janela.")))
    end)
    imgui.end_window()
    if not ok then note_error("window", err) end
    if open == false then cfg.window, win.pinned = false, false; changed_cfg() end
end
local function draw_window()
    if not window_visible() then return end
    local n = push_theme()
    local ok, err = pcall(window_body)
    if n > 0 then imgui.pop_style_color(n) end
    if not ok then error(err, 0) end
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

local STEPS = { { "tick", tick }, { "sound", pump_sound }, { "hud", draw_hud }, { "hotkey", hotkey }, { "window", draw_window }, { "housekeeping", housekeeping } }
re.on_frame(function()
    for _, s in ipairs(STEPS) do
        local ok, err = pcall(s[2])
        if not ok then note_error(s[1], err) end
    end
end)

-- The REFramework menu only gets a shortcut that opens the window
re.on_draw_ui(function()
    local ch, v = imgui.checkbox("Guile Charge Coach (F8)", cfg.window)
    if ch then cfg.window = v; if not v then win.pinned = false end; changed_cfg() end
end)

if re.on_script_reset then
    re.on_script_reset(function()
        trace.starting, trace.testing_sound = false, false
        flush_log(true); flush_diag(); save_cfg(); write_trace("scripts reloaded")
    end)
end

pcall(function()
    diag.reframework = { commit = reframework.get_commit_hash(), date = reframework.get_build_date(), count = reframework.get_commit_count() }
end)
diag.font = { new_api = has_size_api, unit = U, sizes = { F.head.px, F.body.px, F.label.px } }
diag_dirty = true
