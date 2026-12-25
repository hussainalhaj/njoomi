"""Games (migration 13). Run after tool/db_reset.sh: pytest supabase/tests/test_games.py"""
from test_backend import Actor, J, admin, raises, pair, balance


def family(premium=True):
    admin("update billing_config set founding_open = %s", premium)
    p = Actor()
    fid = p.rpc("create_family", "عائلة", "QA", "Asia/Qatar", None)
    admin("update billing_config set founding_open = true")
    cid = p.rpc("create_child", J({"name": "علي", "age": 8}))
    dev = pair(p, [cid])
    return p, fid, cid, dev


def play(dev, cid, lines, score=None, secs=600):
    sid = dev.rpc("start_game", cid, "blocks")
    admin("update game_sessions set started_at = now() - make_interval(secs => %s) where id = %s", secs, sid)
    return sid, dev.rpc("finish_game", sid, score if score is not None else lines * 100, lines)


def test_status_defaults():
    p, fid, cid, dev = family()
    s = dev.rpc("game_status", cid)
    assert s["premium"] and s["enabled"] and s["daily_stars"] == 3 and s["stars_today"] == 0
    assert s["lines_per_star"] == 10
    assert p.rpc("game_status", cid)["daily_stars"] == 3


def test_stars_per_ten_lines_and_daily_cap():
    p, fid, cid, dev = family()
    before = balance(p, cid)[0]
    _, r = play(dev, cid, 25)
    assert r["stars"] == 2 and r["stars_today"] == 2
    _, r = play(dev, cid, 40)
    assert r["stars"] == 1 and r["stars_today"] == 3          # capped at the parent's 3
    _, r = play(dev, cid, 50)
    assert r["stars"] == 0
    assert balance(p, cid)[0] == before + 3
    t = p.q("select type, description from points_transactions where child_id = %s and type = 'game_bonus'", cid)
    assert len(t) == 2 and t[0][1] == 'نجوم لعبة مكعبات علي'


def test_result_counts_once_and_must_be_plausible():
    p, fid, cid, dev = family()
    sid, r = play(dev, cid, 10)
    assert r["stars"] == 1
    again = dev.rpc("finish_game", sid, 99999, 400)
    assert again["already"] is True and again["stars"] == 1
    _, fast = play(dev, cid, 30, secs=3)      # 30 lines in 3 seconds is not real play
    assert fast["stars"] == 0
    raises("INVALID_INPUT", dev.rpc, "finish_game", dev.rpc("start_game", cid, "blocks"), 10, 9999)


def test_parent_controls():
    p, fid, cid, dev = family()
    p.rpc("set_child_game", cid, True, 0)
    _, r = play(dev, cid, 30)
    assert r["stars"] == 0                    # games allowed, but no stars
    p.rpc("set_child_game", cid, False, 5)
    raises("GAME_OFF", dev.rpc, "start_game", cid, "blocks")
    raises("INVALID_INPUT", p.rpc, "set_child_game", cid, True, 11)
    raises("FORBIDDEN", dev.rpc, "set_child_game", cid, True, 10)    # children cannot change it


def test_only_the_childs_device_plays_and_only_premium():
    p, fid, cid, dev = family()
    raises("FORBIDDEN", p.rpc, "start_game", cid, "blocks")          # parents do not earn the child's stars
    stranger = Actor(anonymous=True)
    raises("", stranger.rpc, "start_game", cid, "blocks")
    raises("", stranger.rpc, "game_status", cid)
    # sessions cannot be written directly
    raises("", dev.q, "insert into game_sessions(family_id, child_id, local_date) values (%s, %s, current_date)", fid, cid)
    raises("", dev.q, "update game_sessions set stars = 10")

    fp, ffid, fcid, fdev = family(premium=False)
    assert fdev.rpc("game_status", fcid)["premium"] is False
    raises("PREMIUM_REQUIRED", fdev.rpc, "start_game", fcid, "blocks")
    raises("PREMIUM_REQUIRED", fp.rpc, "set_child_game", fcid, True, 5)


def test_expired_premium_mid_game_gives_no_stars():
    p, fid, cid, dev = family()
    sid = dev.rpc("start_game", cid, "blocks")
    admin("update game_sessions set started_at = now() - interval '10 minutes' where id = %s", sid)
    admin("update families set premium_until = now() - interval '1 minute' where id = %s", fid)
    assert dev.rpc("finish_game", sid, 3000, 30)["stars"] == 0
