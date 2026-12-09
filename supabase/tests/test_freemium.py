"""Freemium rules (migration 12). Run after tool/db_reset.sh: pytest supabase/tests/test_freemium.py"""
from test_backend import Actor, J, admin, raises


def new_family(founding=True):
    admin("update billing_config set founding_open = %s", founding)
    p = Actor()
    fid = p.rpc("create_family", "عائلة", "QA", "Asia/Qatar", None)
    admin("update billing_config set founding_open = true")
    return p, fid


def test_founding_family_gets_90_days_premium():
    p, _ = new_family(True)
    plan = p.rpc("get_plan")
    assert plan["premium"] and plan["founding"] and plan["source"] == "founding"
    assert 89 <= plan["days_left"] <= 90


def test_free_family_limits_children_parents_photos_goals_packs():
    p, fid = new_family(False)
    plan = p.rpc("get_plan")
    assert plan["premium"] is False and plan["founding"] is False
    a = p.rpc("create_child", J({"name": "أ", "age": 8}))
    p.rpc("create_child", J({"name": "ب", "age": 6}))
    raises("PREMIUM_REQUIRED", p.rpc, "create_child", J({"name": "ج", "age": 4}))
    raises("PREMIUM_REQUIRED", p.rpc, "create_guardian_invite")
    rid = p.rpc("upsert_reward", None, J({"name": "هدية", "cost": 50}))
    raises("PREMIUM_REQUIRED", p.rpc, "upsert_reward", rid, J({"image_path": f"{fid}/rewards/x.jpg"}))
    raises("PREMIUM_REQUIRED", p.rpc, "set_child_goal", a, rid)
    raises("PREMIUM_REQUIRED", p.rpc, "install_templates", ["ramadan_fast"], [])
    # core templates stay free
    assert p.rpc("install_templates", ["fajr"], ["ice_cream"])["activities"] == 1


def test_expired_founding_keeps_data_but_blocks_new_premium_actions():
    p, fid = new_family(True)
    for n in "أبجد":
        p.rpc("create_child", J({"name": n, "age": 7}))
    admin("update families set premium_until = now() - interval '1 day' where id = %s", fid)
    plan = p.rpc("get_plan")
    assert plan["premium"] is False and plan["children"] == 4
    raises("PREMIUM_REQUIRED", p.rpc, "create_child", J({"name": "هـ", "age": 5}))


def test_subscription_extends_founding_and_lifetime_wins():
    p, fid = new_family(True)
    admin("insert into purchases(family_id, product_id, kind, purchase_token, state, expires_at)"
          " values (%s, 'njoomi_premium_yearly', 'subscription', 'tok1', 'active', now() + interval '400 days')", fid)
    admin("select app.refresh_family_plan(%s)", fid)
    plan = p.rpc("get_plan")
    assert plan["premium"] and plan["source"] == "subscription" and plan["days_left"] >= 399
    admin("insert into purchases(family_id, product_id, kind, purchase_token, state)"
          " values (%s, 'njoomi_premium_lifetime', 'lifetime', 'tok2', 'purchased')", fid)
    admin("select app.refresh_family_plan(%s)", fid)
    assert p.rpc("get_plan")["lifetime"] is True


def test_parents_cannot_write_purchases():
    p, fid = new_family(False)
    raises("", p.q, "insert into purchases(family_id, product_id, kind, purchase_token, state)"
           " values (%s, 'x', 'lifetime', 'tok3', 'purchased')", fid)
    assert p.rpc("get_plan")["premium"] is False


def test_premium_badges_only_for_premium():
    p, fid = new_family(False)
    rows = dict(p.q("select key, premium from achievements"))
    assert rows["star_of_day"] is False and rows["reading_hero"] is True
