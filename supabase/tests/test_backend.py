"""NJOOMI backend tests.

Runs the real migrations on PostgreSQL 16 with a small Supabase shim
(tests/00_supabase_shim.sql) and calls the RPCs exactly as the app does:
as role `authenticated` with a JWT `sub` claim, so RLS and grants apply.

Run:  ./tool/db_reset.sh && python3 -m pytest -q supabase/tests
"""
import datetime as dt
import json
import threading
import uuid

import psycopg2
import psycopg2.extras
import pytest

DSN = "host=/tmp port=5544 user=postgres dbname=njoomi"
psycopg2.extras.register_uuid()


class DbError(Exception):
    pass


def admin(sql, *args):
    with psycopg2.connect(DSN) as c, c.cursor() as cur:
        cur.execute(sql, args)
        return cur.fetchall() if cur.description else None


class Actor:
    """A signed-in Supabase user (parent, or anonymous child device)."""

    def __init__(self, anonymous=False, email=None):
        self.id = uuid.uuid4()
        self.anon = anonymous
        admin("insert into auth.users(id, email, is_anonymous) values (%s,%s,%s)",
              self.id, email or (None if anonymous else f"{self.id}@example.com"), anonymous)

    def _run(self, sql, args):
        conn = psycopg2.connect(DSN)
        try:
            with conn.cursor() as cur:
                cur.execute("set local role authenticated")
                cur.execute("select set_config('request.jwt.claims', %s, true)",
                            (json.dumps({"sub": str(self.id), "is_anonymous": self.anon, "role": "authenticated"}),))
                cur.execute(sql, args)
                rows = cur.fetchall() if cur.description else None
            conn.commit()
            return rows
        except psycopg2.Error as e:
            conn.rollback()
            raise DbError(e.pgerror.split("\n")[0].replace("ERROR:  ", "") if e.pgerror else str(e)) from None
        finally:
            conn.close()

    def rpc(self, fn, *args):
        ph = ",".join(["%s"] * len(args))
        rows = self._run(f"select public.{fn}({ph})", args)
        return rows[0][0] if rows else None

    def q(self, sql, *args):
        return self._run(sql, args)


def raises(code, fn, *a):
    with pytest.raises(DbError) as e:
        fn(*a)
    assert code in str(e.value), f"expected {code}, got {e.value}"


J = psycopg2.extras.Json


def idem():
    return uuid.uuid4()


# ------------------------------------------------------------------ fixtures
@pytest.fixture
def fam():
    """A family with four children, the prayer templates and rewards installed."""
    p = Actor()
    fid = p.rpc("create_family", "عائلة الاختبار", "QA", "Asia/Qatar", "أبو حمزة")
    kids = {}
    for name, age in [("مريم", 14), ("حمزة", 11), ("جوري", 8), ("علي", 3)]:
        kids[name] = p.rpc("create_child", J({"name": name, "age": age}))
    p.rpc("install_templates",
          ["fajr", "dhuhr", "asr", "maghrib", "isha", "mosque", "homework", "extra_study", "reading", "behavior",
           "tidy_room"],
          ["ice_cream", "new_toy", "special"])
    acts = {r[1]: r[0] for r in p.q("select id, template_key from activities")}
    rewards = {r[1]: r[0] for r in p.q("select id, template_key from rewards")}
    # assign everything to everyone
    for aid in acts.values():
        p.rpc("set_assignments", aid, J([{"child_id": str(c)} for c in kids.values()]))
    # homework is school-days only; make it every day so tests don't depend on today's weekday
    p.rpc("upsert_activity", acts["homework"], J({"category_id": str(p.q(
        "select category_id from activities where id=%s", acts["homework"])[0][0]), "school_days_only": False}))
    today = p.q("select (now() at time zone 'Asia/Qatar')::date")[0][0]
    return dict(parent=p, fid=fid, kids=kids, acts=acts, rewards=rewards, today=today)


def pair(parent, child_ids):
    dev = Actor(anonymous=True)
    code = parent.rpc("create_pairing_code", list(child_ids), "جهاز")["code"]
    assert isinstance(dev.rpc("redeem_pairing_code", code, None), list)
    return dev


def bad_code(dev, code):
    r = dev.rpc("redeem_pairing_code", code, None)
    assert r == {"error": "INVALID_CODE"}, r


def balance(actor, cid):
    s = actor.rpc("get_child_summary", cid)
    return s["available"], s["posted"], s["reserved"]


def give(parent, cid, n):
    parent.rpc("grant_manual_points", cid, n, "رصيد بداية", idem())


# ------------------------------------------------------------------ 1–6 setup & access
def test_register_family_and_children(fam):
    p = fam["parent"]
    assert len(fam["kids"]) == 4
    rows = p.q("select name, ui_mode from children order by age desc")
    assert [r[1] for r in rows] == ["teen", "standard", "standard", "early"]
    raises("ALREADY_MEMBER", p.rpc, "create_family", "ثانية", "QA", "Asia/Qatar", None)


def test_anonymous_cannot_create_family():
    raises("FORBIDDEN", Actor(anonymous=True).rpc, "create_family", "x", "QA", "Asia/Qatar", None)


def test_different_points_per_child(fam):
    p, k, a = fam["parent"], fam["kids"], fam["acts"]
    p.rpc("set_assignments", a["tidy_room"], J([{"child_id": str(k["مريم"]), "points_override": 5},
                                                 {"child_id": str(k["علي"]), "points_override": 30}]))
    p.rpc("record_activity", k["مريم"], a["tidy_room"], idem(), None, J({}))
    p.rpc("record_activity", k["علي"], a["tidy_room"], idem(), None, J({}))
    assert balance(p, k["مريم"])[0] == 5
    assert balance(p, k["علي"])[0] == 30
    # حمزة was unassigned by omission
    raises("NOT_SCHEDULED", p.rpc, "record_activity", k["حمزة"], a["tidy_room"], idem(), None, J({}))


def test_child_device_sees_only_itself(fam):
    p, k = fam["parent"], fam["kids"]
    dev = pair(p, [k["حمزة"]])
    names = [r[0] for r in dev.q("select name from children")]
    assert names == ["حمزة"]
    raises("FORBIDDEN", dev.rpc, "get_child_summary", k["مريم"])
    assert dev.q("select count(*) from family_members")[0][0] == 0
    # cannot read PIN hashes even for itself
    raises("permission denied", dev.q, "select pin_hash from children")


# ------------------------------------------------------------------ 7–10 submissions
def test_submit_pending_approve_credit(fam):
    p, k, a = fam["parent"], fam["kids"], fam["acts"]
    dev = pair(p, [k["حمزة"]])
    r = dev.rpc("submit_activity", k["حمزة"], a["homework"], idem(), None, J({}))
    assert r["status"] == "pending"
    assert balance(dev, k["حمزة"])[0] == 0          # pending does not award points
    n = p.q("select count(*) from notifications where recipient_user_id = %s and kind='submission'", p.id)[0][0]
    assert n == 1
    assert p.rpc("approve_submissions", [uuid.UUID(r["id"])]) == 1
    assert balance(dev, k["حمزة"])[0] == 20
    assert p.rpc("approve_submissions", [uuid.UUID(r["id"])]) == 0  # second approval is a no-op
    assert balance(dev, k["حمزة"])[0] == 20


def test_duplicate_submissions_no_duplicate_points(fam):
    p, k, a = fam["parent"], fam["kids"], fam["acts"]
    dev = pair(p, [k["حمزة"]])
    key = idem()
    r1 = dev.rpc("submit_activity", k["حمزة"], a["homework"], key, None, J({}))
    r2 = dev.rpc("submit_activity", k["حمزة"], a["homework"], key, None, J({}))  # retried request
    assert r1["id"] == r2["id"]
    raises("LIMIT_REACHED", dev.rpc, "submit_activity", k["حمزة"], a["homework"], idem(), None, J({}))
    p.rpc("approve_submissions", [uuid.UUID(r1["id"])])
    raises("LIMIT_REACHED", p.rpc, "record_activity", k["حمزة"], a["homework"], idem(), None, J({}))
    assert balance(p, k["حمزة"])[0] == 20


def test_returned_can_be_resubmitted(fam):
    p, k, a = fam["parent"], fam["kids"], fam["acts"]
    dev = pair(p, [k["جوري"]])
    r = dev.rpc("submit_activity", k["جوري"], a["tidy_room"], idem(), None, J({}))
    p.rpc("review_submissions", [uuid.UUID(r["id"])], "return", "الغرفة تحتاج ترتيب السرير")
    r2 = dev.rpc("submit_activity", k["جوري"], a["tidy_room"], idem(), None, J({}))
    assert r2["status"] == "pending"


def test_child_cannot_approve_or_record(fam):
    p, k, a = fam["parent"], fam["kids"], fam["acts"]
    dev = pair(p, [k["حمزة"]])
    r = dev.rpc("submit_activity", k["حمزة"], a["homework"], idem(), None, J({}))
    raises("FORBIDDEN", dev.rpc, "approve_submissions", [uuid.UUID(r["id"])])
    raises("FORBIDDEN", dev.rpc, "record_activity", k["حمزة"], a["tidy_room"], idem(), None, J({}))
    raises("FORBIDDEN", dev.rpc, "grant_manual_points", k["حمزة"], 1000, "please", idem())
    raises("FORBIDDEN", dev.rpc, "upsert_reward", None, J({"name": "x", "cost": 1}))
    raises("FORBIDDEN", dev.rpc, "evaluate_behavior", k["حمزة"], a["behavior"], idem(), "excellent", [], None, None)
    raises("PARENT_ONLY", dev.rpc, "submit_activity", k["حمزة"], a["behavior"], idem(), None, J({}))


def test_no_direct_table_writes(fam):
    p, k = fam["parent"], fam["kids"]
    dev = pair(p, [k["حمزة"]])
    for actor in (p, dev):
        raises("permission denied", actor.q, "update points_accounts set posted_balance = 99999")
        raises("permission denied", actor.q,
               "insert into points_transactions(family_id, child_id, type, amount, source_event, description) "
               "values (%s,%s,'manual_bonus',500,'x','x')", fam["fid"], k["حمزة"])
        raises("permission denied", actor.q, "update rewards set cost = 1")
        raises("permission denied", actor.q, "update activities set default_points = 1000")


# ------------------------------------------------------------------ 11–13 prayers & limits
PRAYERS = ["fajr", "dhuhr", "asr", "maghrib", "isha"]


def test_five_prayer_bonus_once_and_recalculated(fam):
    p, k, a = fam["parent"], fam["kids"], fam["acts"]
    c = k["مريم"]
    tx_ids = []
    for pr in PRAYERS:
        p.rpc("record_activity", c, a[pr], idem(), None, J({}))
    assert balance(p, c)[0] == 50 + 20
    bonus = p.q("select count(*) from points_transactions where child_id=%s and type='daily_bonus'", c)[0][0]
    assert bonus == 1
    # re-running bonus calculation never duplicates it
    admin("select app.recompute_prayer_bonus(%s, %s)", c, fam["today"])
    assert balance(p, c)[0] == 70
    # reversing one approved prayer removes the bonus as well
    tx = p.q("select id from points_transactions where child_id=%s and activity_id=%s", c, a["isha"])[0][0]
    p.rpc("reverse_transaction", tx, "سُجّلت بالخطأ")
    assert balance(p, c)[0] == 40
    # approving it again restores exactly one bonus
    p.rpc("record_activity", c, a["isha"], idem(), None, J({}))
    assert balance(p, c)[0] == 70


def test_no_bonus_when_prayer_excused(fam):
    p, k, a = fam["parent"], fam["kids"], fam["acts"]
    c = k["مريم"]
    p.rpc("set_day_status", c, [a["fajr"]], fam["today"], "excused")
    for pr in PRAYERS[1:]:
        p.rpc("record_activity", c, a[pr], idem(), None, J({}))
    assert balance(p, c)[0] == 40                      # no penalty, no bonus
    raises("EXCUSED", p.rpc, "record_activity", c, a["fajr"], idem(), None, J({}))
    day = p.rpc("get_child_day", c, None)
    fajr = next(x for x in day["activities"] if x["prayer_key"] == "fajr")
    assert fajr["day_status"] == "excused"


def test_mosque_bonus_not_duplicated(fam):
    p, k, a = fam["parent"], fam["kids"], fam["acts"]
    c = k["حمزة"]
    p.rpc("record_activity", c, a["maghrib"], idem(), None, J({}))
    p.rpc("record_activity", c, a["mosque"], idem(), None, J({"prayer_activity_id": str(a["maghrib"])}))
    assert balance(p, c)[0] == 25
    raises("DUPLICATE", p.rpc, "record_activity", c, a["mosque"], idem(), None,
           J({"prayer_activity_id": str(a["maghrib"])}))
    raises("PRAYER_REQUIRED", p.rpc, "record_activity", c, a["mosque"], idem(), None, J({}))
    p.rpc("update_family_settings", J({"mosque_max_per_day": 1}))
    raises("LIMIT_REACHED", p.rpc, "record_activity", c, a["mosque"], idem(), None,
           J({"prayer_activity_id": str(a["isha"])}))


def test_daily_limit_extra_study(fam):
    p, k, a = fam["parent"], fam["kids"], fam["acts"]
    c = k["مريم"]
    for _ in range(2):
        p.rpc("record_activity", c, a["extra_study"], idem(), None, J({"duration_minutes": 30}))
    raises("LIMIT_REACHED", p.rpc, "record_activity", c, a["extra_study"], idem(), None, J({"duration_minutes": 30}))
    assert balance(p, c)[0] == 50


def test_concurrent_submissions_respect_limit(fam):
    p, k, a = fam["parent"], fam["kids"], fam["acts"]
    dev = pair(p, [k["حمزة"]])
    results = []

    def go():
        try:
            results.append(dev.rpc("submit_activity", k["حمزة"], a["homework"], idem(), None, J({}))["status"])
        except DbError as e:
            results.append(str(e))

    ts = [threading.Thread(target=go) for _ in range(8)]
    [t.start() for t in ts]
    [t.join() for t in ts]
    assert results.count("pending") == 1


# ------------------------------------------------------------------ 14–15 history & dates
def test_editing_points_keeps_history(fam):
    p, k, a = fam["parent"], fam["kids"], fam["acts"]
    c = k["جوري"]
    dev = pair(p, [c])
    pending = dev.rpc("submit_activity", c, a["homework"], idem(), None, J({}))
    p.rpc("record_activity", c, a["tidy_room"], idem(), None, J({}))
    cat = p.q("select category_id from activities where id=%s", a["tidy_room"])[0][0]
    p.rpc("upsert_activity", a["tidy_room"], J({"category_id": str(cat), "default_points": 99}))
    cat2 = p.q("select category_id from activities where id=%s", a["homework"])[0][0]
    p.rpc("upsert_activity", a["homework"], J({"category_id": str(cat2), "default_points": 99}))
    p.rpc("approve_submissions", [uuid.UUID(pending["id"])])
    amounts = sorted(r[0] for r in p.q("select amount from points_transactions where child_id=%s", c))
    assert amounts == [10, 20]   # old values, snapshotted at submission time


def test_correction_window_and_dates(fam):
    p, k, a = fam["parent"], fam["kids"], fam["acts"]
    c, t = k["علي"], fam["today"]
    p.rpc("record_activity", c, a["tidy_room"], idem(), t - dt.timedelta(days=7), J({}))
    raises("DATE_OUT_OF_RANGE", p.rpc, "record_activity", c, a["tidy_room"], idem(), t - dt.timedelta(days=8), J({}))
    raises("FUTURE_DATE", p.rpc, "record_activity", c, a["tidy_room"], idem(), t + dt.timedelta(days=1), J({}))
    # a new day's activity is available again; points are never reset
    p.rpc("record_activity", c, a["tidy_room"], idem(), t, J({}))
    assert balance(p, c)[0] == 20
    row = p.q("select local_date, reviewed_at::date from activity_submissions where child_id=%s order by local_date", c)[0]
    assert row[0] == t - dt.timedelta(days=7)       # original activity date kept separately


def test_device_clock_cannot_create_credits(fam):
    """The child app may send a date (offline queue) but the server bounds it."""
    p, k, a = fam["parent"], fam["kids"], fam["acts"]
    dev = pair(p, [k["حمزة"]])
    t = fam["today"]
    raises("FUTURE_DATE", dev.rpc, "submit_activity", k["حمزة"], a["tidy_room"], idem(), t + dt.timedelta(days=1), J({}))
    raises("DATE_OUT_OF_RANGE", dev.rpc, "submit_activity", k["حمزة"], a["tidy_room"], idem(),
           t - dt.timedelta(days=3), J({}))
    # yesterday (offline) is accepted once, as pending, and marked offline
    r = dev.rpc("submit_activity", k["حمزة"], a["tidy_room"], idem(), t - dt.timedelta(days=1), J({}))
    assert r["status"] == "pending"
    raises("LIMIT_REACHED", dev.rpc, "submit_activity", k["حمزة"], a["tidy_room"], idem(),
           t - dt.timedelta(days=1), J({}))


def test_offline_queue_sync_idempotent(fam):
    p, k, a = fam["parent"], fam["kids"], fam["acts"]
    dev = pair(p, [k["حمزة"]])
    key = idem()
    for _ in range(3):   # the app retries the same queued item after reconnecting
        dev.rpc("submit_activity", k["حمزة"], a["tidy_room"], key, fam["today"], J({}))
    assert p.q("select count(*) from activity_submissions where child_id=%s", k["حمزة"])[0][0] == 1


def test_auto_approval_off_by_default_and_optional(fam):
    p, k, a = fam["parent"], fam["kids"], fam["acts"]
    c = k["جوري"]
    dev = pair(p, [c])
    cat = p.q("select category_id from activities where id=%s", a["reading"])[0][0]
    p.rpc("upsert_activity", a["reading"], J({"category_id": str(cat), "requires_approval": False}))
    # timer shorter than the 20-minute target -> stays pending
    r = dev.rpc("submit_activity", c, a["reading"], idem(), None, J({"duration_minutes": 5}))
    assert r["status"] == "pending"
    p.rpc("cancel_submission", uuid.UUID(r["id"]))
    r = dev.rpc("submit_activity", c, a["reading"], idem(), None, J({"duration_minutes": 20, "book_title": "كليلة ودمنة"}))
    assert r["status"] == "approved" and balance(p, c)[0] == 15


def test_behavior_evaluation(fam):
    p, k, a = fam["parent"], fam["kids"], fam["acts"]
    c = k["حمزة"]
    p.rpc("evaluate_behavior", c, a["behavior"], idem(), "very_good", ["التعاون"], "تعاون رائع اليوم", None)
    assert balance(p, c)[0] == 15
    raises("LIMIT_REACHED", p.rpc, "evaluate_behavior", c, a["behavior"], idem(), "excellent", [], None, None)
    # a low rating gives 0 and never deducts
    p.rpc("evaluate_behavior", k["علي"], a["behavior"], idem(), "needs_improvement", [], None, None)
    assert balance(p, k["علي"])[0] == 0


# ------------------------------------------------------------------ 16–25 rewards
def test_redemption_flow_matches_spec_example(fam):
    p, k, r = fam["parent"], fam["kids"], fam["rewards"]
    c = k["مريم"]
    dev = pair(p, [c])
    give(p, c, 500)
    p.rpc("record_activity", c, fam["acts"]["homework"], idem(), None, J({}))
    p.rpc("record_activity", c, fam["acts"]["reading"], idem(), None, J({"duration_minutes": 20}))
    req = dev.rpc("request_redemption", c, r["ice_cream"], idem())
    assert (balance(dev, c)) == (435, 535, 100)
    p.rpc("decide_redemption", uuid.UUID(req["id"]), True, None)
    assert balance(dev, c) == (435, 435, 0)
    debits = p.q("select count(*) from points_transactions where redemption_id=%s and type='redemption_debit'",
                 uuid.UUID(req["id"]))[0][0]
    assert debits == 1
    raises("INVALID_STATE", p.rpc, "decide_redemption", uuid.UUID(req["id"]), True, None)
    p.rpc("confirm_delivery", uuid.UUID(req["id"]))
    raises("INVALID_STATE", p.rpc, "refund_redemption", uuid.UUID(req["id"]), "لا")  # delivered: no casual refund


def test_insufficient_points_and_reject_releases(fam):
    p, k, r = fam["parent"], fam["kids"], fam["rewards"]
    c = k["جوري"]
    dev = pair(p, [c])
    give(p, c, 120)
    raises("INSUFFICIENT_POINTS", dev.rpc, "request_redemption", c, r["new_toy"], idem())
    req = dev.rpc("request_redemption", c, r["ice_cream"], idem())
    raises("INSUFFICIENT_POINTS", dev.rpc, "request_redemption", c, r["ice_cream"], idem())  # 20 left
    p.rpc("decide_redemption", uuid.UUID(req["id"]), False, "بعد الغداء")
    assert balance(dev, c) == (120, 120, 0)


def test_child_can_cancel_pending(fam):
    p, k, r = fam["parent"], fam["kids"], fam["rewards"]
    c = k["جوري"]
    dev = pair(p, [c])
    give(p, c, 100)
    req = dev.rpc("request_redemption", c, r["ice_cream"], idem())
    dev.rpc("cancel_redemption", uuid.UUID(req["id"]))
    assert balance(dev, c) == (100, 100, 0)


def test_concurrent_redemptions_cannot_overspend(fam):
    p, k, r = fam["parent"], fam["kids"], fam["rewards"]
    c = k["حمزة"]
    dev = pair(p, [c])
    give(p, c, 250)
    ok = []

    def go():
        try:
            dev.rpc("request_redemption", c, r["ice_cream"], idem())
            ok.append(1)
        except DbError:
            pass

    ts = [threading.Thread(target=go) for _ in range(10)]
    [t.start() for t in ts]
    [t.join() for t in ts]
    assert len(ok) == 2
    assert balance(p, c) == (50, 250, 200)


def test_limited_inventory_not_oversold(fam):
    p, k = fam["parent"], fam["kids"]
    rid = p.rpc("upsert_reward", None, J({"name": "تذكرة سينما", "cost": 10, "inventory": 3}))
    devs = []
    for c in k.values():
        give(p, c, 100)
        devs.append((pair(p, [c]), c))
    ok = []

    def go(dev, c):
        for _ in range(2):
            try:
                dev.rpc("request_redemption", c, rid, idem())
                ok.append(1)
            except DbError:
                pass

    ts = [threading.Thread(target=go, args=d) for d in devs]
    [t.start() for t in ts]
    [t.join() for t in ts]
    assert len(ok) == 3
    assert p.q("select inventory from rewards where id=%s", rid)[0][0] == 0


def test_reward_cost_change_does_not_affect_requests(fam):
    p, k, r = fam["parent"], fam["kids"], fam["rewards"]
    c = k["مريم"]
    give(p, c, 300)
    req = p.rpc("request_redemption", c, r["ice_cream"], idem())
    p.rpc("upsert_reward", r["ice_cream"], J({"cost": 250, "name": "آيس كريم كبير"}))
    p.rpc("decide_redemption", uuid.UUID(req["id"]), True, None)
    assert balance(p, c)[0] == 200
    snap = p.q("select reward_name, cost from reward_redemptions where id=%s", uuid.UUID(req["id"]))[0]
    assert snap == ("آيس كريم", 100)


def test_refund_cannot_duplicate(fam):
    p, k, r = fam["parent"], fam["kids"], fam["rewards"]
    c = k["مريم"]
    give(p, c, 100)
    req = uuid.UUID(p.rpc("request_redemption", c, r["ice_cream"], idem())["id"])
    p.rpc("decide_redemption", req, True, None)
    assert balance(p, c)[0] == 0
    p.rpc("refund_redemption", req, "المحل مغلق")
    raises("INVALID_STATE", p.rpc, "refund_redemption", req, "مرة ثانية")
    assert balance(p, c)[0] == 100


def test_ineligible_reward_hidden_and_blocked(fam):
    p, k, r = fam["parent"], fam["kids"], fam["rewards"]
    p.rpc("set_reward_children", r["special"], False, [k["مريم"]])
    dev = pair(p, [k["علي"]])
    give(p, k["علي"], 5000)
    names = [x[0] for x in dev.q("select name from rewards")]
    assert "مكافأة خاصة" not in names and "آيس كريم" in names
    raises("NOT_AVAILABLE", dev.rpc, "request_redemption", k["علي"], r["special"], idem())


def test_goal_does_not_reserve(fam):
    p, k, r = fam["parent"], fam["kids"], fam["rewards"]
    c = k["جوري"]
    dev = pair(p, [c])
    give(p, c, 600)
    dev.rpc("set_child_goal", c, r["new_toy"])
    s = dev.rpc("get_child_summary", c)
    assert s["goal"]["cost"] == 750 and s["available"] == 600 and s["reserved"] == 0


# ------------------------------------------------------------------ corrections & ledger
def test_corrections_need_reason_and_cannot_go_negative(fam):
    p, k, r = fam["parent"], fam["kids"], fam["rewards"]
    c = k["حمزة"]
    raises("REASON_REQUIRED", p.rpc, "grant_manual_points", c, 50, " ", idem())
    give(p, c, 100)
    p.rpc("request_redemption", c, r["ice_cream"], idem())        # reserves 100
    raises("INSUFFICIENT_POINTS", p.rpc, "grant_manual_points", c, -10, "تصحيح خطأ", idem())
    tx = p.q("select id from points_transactions where child_id=%s", c)[0][0]
    raises("INSUFFICIENT_POINTS", p.rpc, "reverse_transaction", tx, "خطأ")
    assert balance(p, c) == (0, 100, 100)


def test_ledger_immutable(fam):
    p, k = fam["parent"], fam["kids"]
    give(p, k["علي"], 10)
    with pytest.raises(psycopg2.Error):
        admin("update points_transactions set amount = 1000")
    with pytest.raises(psycopg2.Error):
        admin("delete from points_transactions")


def test_reverse_only_once(fam):
    p, k = fam["parent"], fam["kids"]
    c = k["علي"]
    give(p, c, 30)
    tx = p.q("select id from points_transactions where child_id=%s", c)[0][0]
    p.rpc("reverse_transaction", tx, "خطأ في الإدخال")
    raises("ALREADY_REVERSED", p.rpc, "reverse_transaction", tx, "مرة أخرى")
    assert balance(p, c)[0] == 0


def test_reports_match_ledger(fam):
    p, k, a, r = fam["parent"], fam["kids"], fam["acts"], fam["rewards"]
    for c in k.values():
        give(p, c, 200)
        p.rpc("record_activity", c, a["fajr"], idem(), None, J({}))
    req = p.rpc("request_redemption", k["مريم"], r["ice_cream"], idem())
    p.rpc("decide_redemption", uuid.UUID(req["id"]), True, None)
    rep = p.rpc("family_report", fam["today"] - dt.timedelta(days=6), fam["today"], None)
    for row in rep["by_child"]:
        posted = p.q("select posted_balance from points_accounts where child_id=%s", uuid.UUID(row["child_id"]))[0][0]
        ledger = p.q("select coalesce(sum(amount),0) from points_transactions where child_id=%s",
                     uuid.UUID(row["child_id"]))[0][0]
        assert posted == ledger == row["earned"] - row["redeemed"]
    worship = next(x for x in rep["by_category"] if x["key"] == "worship")
    assert worship["approved"] == 4 and worship["points"] == 40


# ------------------------------------------------------------------ 28 tenant isolation
def test_family_isolation(fam):
    a_parent, k = fam["parent"], fam["kids"]
    give(a_parent, k["مريم"], 100)
    b = Actor()
    b.rpc("create_family", "عائلة ب", "QA", "Asia/Qatar", None)
    b_child = b.rpc("create_child", J({"name": "سلمان", "age": 9}))
    # nothing of family A is visible to B
    for t in ["families", "children", "activities", "rewards", "points_transactions", "activity_submissions",
              "reward_redemptions", "points_accounts", "notifications", "family_members", "child_devices"]:
        rows = b.q(f"select family_id from {t}" if t != "families" else "select id from families")
        assert all(r[0] != fam["fid"] for r in rows), t
    # and no RPC accepts A's identifiers
    raises("FORBIDDEN", b.rpc, "get_child_summary", k["مريم"])
    raises("FORBIDDEN", b.rpc, "record_activity", k["مريم"], fam["acts"]["fajr"], idem(), None, J({}))
    raises("FORBIDDEN", b.rpc, "grant_manual_points", k["مريم"], 5, "x y", idem())
    raises("FORBIDDEN", b.rpc, "update_child", k["مريم"], J({"name": "hack"}))
    raises("INVALID_INPUT", b.rpc, "create_pairing_code", [k["مريم"]], None)
    raises("NOT_FOUND", b.rpc, "set_assignments", fam["acts"]["fajr"], J([{"child_id": str(b_child)}]))
    raises("NOT_AVAILABLE", b.rpc, "request_redemption", b_child, fam["rewards"]["ice_cream"], idem())
    tx = a_parent.q("select id from points_transactions limit 1")[0][0]
    raises("FORBIDDEN", b.rpc, "reverse_transaction", tx, "سرقة")
    # B's activity cannot be assigned to A's child
    cat = b.q("select id from activity_categories where key='other'")[0][0]
    b_act = b.rpc("upsert_activity", None, J({"name": "نشاط", "category_id": str(cat), "default_points": 5}))
    raises("violates foreign key", b.rpc, "set_assignments", b_act, J([{"child_id": str(k["مريم"])}]))
    # A child device of A cannot touch B
    dev = pair(a_parent, [k["مريم"]])
    raises("FORBIDDEN", dev.rpc, "submit_activity", b_child, b_act, idem(), None, J({}))


def test_storage_isolation(fam):
    p, k = fam["parent"], fam["kids"]
    fid = fam["fid"]
    own = f"{fid}/children/{k['مريم']}/a.jpg"
    sib = f"{fid}/children/{k['حمزة']}/b.jpg"
    p.q("insert into storage.objects(bucket_id, name) values ('family-media', %s), ('family-media', %s)", own, sib)
    b = Actor()
    b.rpc("create_family", "عائلة ب", "QA", "Asia/Qatar", None)
    assert b.q("select count(*) from storage.objects")[0][0] == 0
    raises("row-level security", b.q, "insert into storage.objects(bucket_id, name) values ('family-media', %s)",
           f"{fid}/children/x/evil.jpg")
    dev = pair(p, [k["مريم"]])
    assert [r[0] for r in dev.q("select name from storage.objects")] == [own]   # not the sibling's photo
    raises("row-level security", dev.q, "insert into storage.objects(bucket_id, name) values ('family-media', %s)",
           f"{fid}/children/{k['مريم']}/c.jpg")
    raises("INVALID_INPUT", p.rpc, "update_child", k["مريم"], J({"photo_path": f"{uuid.uuid4()}/children/x/y.jpg"}))


# ------------------------------------------------------------------ devices, PINs, guardians
def test_pairing_code_single_use_and_revocation(fam):
    p, k, a = fam["parent"], fam["kids"], fam["acts"]
    code = p.rpc("create_pairing_code", [k["حمزة"]], None)["code"]
    d1, d2 = Actor(anonymous=True), Actor(anonymous=True)
    d1.rpc("redeem_pairing_code", code, None)
    bad_code(d2, code)
    raises("PARENT_ACCOUNT", p.rpc, "redeem_pairing_code", code, None)
    d1.rpc("submit_activity", k["حمزة"], a["tidy_room"], idem(), None, J({}))
    p.rpc("revoke_device", d1.id)
    raises("FORBIDDEN", d1.rpc, "get_child_summary", k["حمزة"])
    raises("FORBIDDEN", d1.rpc, "submit_activity", k["حمزة"], a["fajr"], idem(), None, J({}))
    assert d1.q("select count(*) from children")[0][0] == 0


def test_expired_code_and_rate_limit(fam):
    p, k = fam["parent"], fam["kids"]
    code = p.rpc("create_pairing_code", [k["حمزة"]], None)["code"]
    admin("update pairing_tokens set expires_at = now() - interval '1 second'")
    dev = Actor(anonymous=True)
    bad_code(dev, code)
    for _ in range(9):
        bad_code(dev, "WRONG123")
    raises("RATE_LIMITED", dev.rpc, "redeem_pairing_code", "WRONG123", None)


def test_shared_device_pin(fam):
    p, k, a = fam["parent"], fam["kids"], fam["acts"]
    p.rpc("set_child_pin", k["مريم"], "4821")
    raises("INVALID_PIN", p.rpc, "set_child_pin", k["حمزة"], "12")
    dev = pair(p, [k["مريم"], k["علي"]])          # shared tablet
    prof = {x["name"]: x for x in dev.rpc("get_device_profiles")}
    assert prof["مريم"]["has_pin"] and not prof["مريم"]["unlocked"] and prof["علي"]["unlocked"]
    raises("FORBIDDEN", dev.rpc, "get_child_summary", k["مريم"])
    dev.rpc("get_child_summary", k["علي"])        # no PIN: open
    assert dev.rpc("unlock_child", k["مريم"], "0000") is False
    assert dev.rpc("unlock_child", k["مريم"], "4821") is True
    dev.rpc("submit_activity", k["مريم"], a["fajr"], idem(), None, J({}))
    dev.rpc("lock_child", k["مريم"])
    raises("FORBIDDEN", dev.rpc, "get_child_summary", k["مريم"])
    for _ in range(5):
        dev.rpc("unlock_child", k["مريم"], "1111")
    raises("RATE_LIMITED", dev.rpc, "unlock_child", k["مريم"], "4821")
    assert admin("select pin_hash like '$2%%' from children where id=%s", k["مريم"])[0][0]


def test_guardian_invite(fam):
    p = fam["parent"]
    code = p.rpc("create_guardian_invite")
    g = Actor()
    g.rpc("accept_guardian_invite", code, "أم حمزة")
    assert g.rpc("get_parent_dashboard")["role"] == "guardian"
    raises("FORBIDDEN", g.rpc, "create_guardian_invite")              # owner only
    assert Actor().rpc("accept_guardian_invite", code, None) is None  # single use
    raises("FORBIDDEN", Actor(anonymous=True).rpc, "accept_guardian_invite", code, None)


def test_parent_email_invite(fam):
    p = fam["parent"]
    p.rpc("create_parent_email_invite", "Mama@Example.com ")
    assert [r[0] for r in p.q("select email from list_parent_invites()")] == ["mama@example.com"]
    raises("INVALID_EMAIL", p.rpc, "create_parent_email_invite", "not-an-email")
    raises("SELF_INVITE", p.rpc, "create_parent_email_invite", f"{p.id}@example.com")
    # someone else signing in gets nothing
    assert Actor().rpc("accept_my_email_invite") is None
    # an unconfirmed account with that email is not joined
    u = Actor(email="mama@example.com")
    admin("update auth.users set email_confirmed_at = null where id=%s", u.id)
    assert u.rpc("accept_my_email_invite") is None
    admin("update auth.users set email_confirmed_at = now() where id=%s", u.id)
    inv = u.rpc("get_my_email_invite")
    assert inv["family_name"] == "عائلة الاختبار" and inv["inviter_name"] == "أبو حمزة"
    assert u.rpc("accept_my_email_invite") == fam["fid"]
    d = u.rpc("get_parent_dashboard")
    assert d["role"] == "guardian"
    assert u.rpc("accept_my_email_invite") is None                      # already a member
    assert p.q("select count(*) from list_parent_invites()")[0][0] == 0  # used up
    raises("ALREADY_MEMBER", p.rpc, "create_parent_email_invite", "mama@example.com")
    # only the owner can invite or export (product decision NJM-037), and an invite can be revoked
    raises("FORBIDDEN", u.rpc, "create_parent_email_invite", "grandma@example.com")
    raises("FORBIDDEN", u.rpc, "export_family_data")
    assert p.rpc("export_family_data")["family"]["id"] == str(fam["fid"])
    p.rpc("create_parent_email_invite", "grandma@example.com")
    p.rpc("revoke_parent_invite", "grandma@example.com")
    assert Actor(email="grandma@example.com").rpc("accept_my_email_invite") is None
    raises("FORBIDDEN", Actor(anonymous=True).rpc, "accept_my_email_invite")


def test_decline_invite_and_removal_notice(fam):
    p = fam["parent"]
    p.rpc("create_parent_email_invite", "dad2@example.com")
    u = Actor(email="dad2@example.com")
    assert u.rpc("get_my_email_invite") is not None
    u.rpc("decline_my_email_invite")
    assert u.rpc("get_my_email_invite") is None
    assert u.rpc("accept_my_email_invite") is None
    raises("FORBIDDEN", u.rpc, "get_parent_dashboard")                 # not a member
    # removed co-parent sees a one-time notice
    p.rpc("create_parent_email_invite", "mum2@example.com")
    m = Actor(email="mum2@example.com")
    m.rpc("accept_my_email_invite")
    p.rpc("remove_guardian", m.id)
    assert m.rpc("take_removal_notice") == "عائلة الاختبار"
    assert m.rpc("take_removal_notice") is None


def test_leave_family_and_delete_login(fam):
    p = fam["parent"]
    p.rpc("create_parent_email_invite", "co@example.com")
    g = Actor(email="co@example.com")
    g.rpc("accept_my_email_invite")
    admin("insert into family_invites(family_id, code_hash, expires_at, created_by, email) "
          "values (%s, md5(random()::text), now() + interval '1 day', %s, 'grandpa@example.com')", fam["fid"], g.id)
    raises("OWNER_MUST_DELETE_FAMILY", p.rpc, "leave_family")
    g.rpc("leave_family")
    raises("FORBIDDEN", g.rpc, "get_parent_dashboard")
    admin("delete from auth.users where id=%s", g.id)                    # the family keeps its history
    assert admin("select count(*) from family_invites where email='grandpa@example.com' and created_by is null")[0][0] == 1
    # the owner's login can be deleted once the family is gone, even though it created many rows
    p.rpc("delete_family", "عائلة الاختبار")
    admin("delete from auth.users where id=%s", p.id)
    assert admin("select count(*) from auth.users where id=%s", p.id)[0][0] == 0


def test_codes_are_unambiguous(fam):
    p = fam["parent"]
    codes = [p.rpc("create_pairing_code", [fam["kids"]["علي"]], None)["code"] for _ in range(40)]
    joined = "".join(codes)
    assert all(len(c) == 8 for c in codes)
    assert not set(joined) & set("O0I1L")


def test_failed_pairing_discards_temporary_login(fam):
    dev = Actor(anonymous=True)
    bad_code(dev, "ZZZZZZZZ")
    dev.rpc("discard_unpaired_device")
    assert admin("select count(*) from auth.users where id=%s", dev.id)[0][0] == 0
    ok = pair(fam["parent"], [fam["kids"]["علي"]])
    ok.rpc("discard_unpaired_device")                                  # paired devices are kept
    assert admin("select count(*) from auth.users where id=%s", ok.id)[0][0] == 1


def test_quick_assign_for_new_child(fam):
    p = fam["parent"]
    c = p.rpc("create_child", J({"name": "جديد", "age": 6}))
    acts = list(fam["acts"].values())[:3]
    assert p.rpc("assign_activities_to_child", c, acts) == 3
    assert p.rpc("assign_activities_to_child", c, acts) == 3             # repeat is harmless
    n = p.q("select count(*) from activity_assignments where child_id=%s and is_active", c)[0][0]
    assert n == 3
    other = Actor()
    other.rpc("create_family", "عائلة أخرى", "QA", "Asia/Qatar", "أب")
    raises("NOT_FOUND", other.rpc, "assign_activities_to_child", c, acts)


# ------------------------------------------------------------------ achievements & notifications
def test_first_reward_achievement_and_notifications(fam):
    p, k, r = fam["parent"], fam["kids"], fam["rewards"]
    c = k["جوري"]
    dev = pair(p, [c])
    give(p, c, 100)
    req = dev.rpc("request_redemption", c, r["ice_cream"], idem())
    p.rpc("decide_redemption", uuid.UUID(req["id"]), True, None)
    keys = [x[0] for x in dev.q("select a.key from child_achievements ca join achievements a on a.id = ca.achievement_id")]
    assert "first_reward" in keys
    titles = [x[0] for x in dev.q("select title from notifications")]
    assert "تمت الموافقة على مكافأتك" in titles
    dev.rpc("mark_notifications_read", None, c)
    assert dev.rpc("get_child_summary", c)["unread"] == 0


# ------------------------------------------------------------------ 36 export & deletion
def test_export_and_delete(fam):
    p, k = fam["parent"], fam["kids"]
    give(p, k["مريم"], 100)
    ex = p.rpc("export_family_data")
    assert len(ex["children"]) == 4 and "pin_hash" not in ex["children"][0] and len(ex["transactions"]) == 1
    raises("CONFIRMATION_MISMATCH", p.rpc, "delete_family", "اسم خطأ")
    code = p.rpc("create_guardian_invite")
    g = Actor()
    g.rpc("accept_guardian_invite", code, None)
    raises("FORBIDDEN", g.rpc, "delete_family", "عائلة الاختبار")
    p.rpc("delete_family", "عائلة الاختبار")
    assert admin("select count(*) from children where family_id=%s", fam["fid"])[0][0] == 0
    assert admin("select count(*) from points_transactions where family_id=%s", fam["fid"])[0][0] == 0
    # the parent can start over
    p.rpc("create_family", "عائلة جديدة", "QA", "Asia/Qatar", None)


# ------------------------------------------------------------------ catalog extensions (migration 06)
def _new_activity(p, kids, data):
    cat = p.q("select id from activity_categories where family_id is null order by sort_order limit 1")[0][0]
    aid = p.rpc("upsert_activity", None, J({"category_id": str(cat), "name": "نشاط", "default_points": 10, **data}))
    p.rpc("set_assignments", aid, J([{"child_id": str(c)} for c in kids]))
    return aid


def test_monthly_activity_once_per_month(fam):
    p, k, t = fam["parent"], fam["kids"], fam["today"]
    c = k["مريم"]
    aid = _new_activity(p, [c], {"kind": "monthly", "period": "month", "frequency_label": "شهري"})
    p.rpc("record_activity", c, aid, idem(), t, J({}))
    other = t - dt.timedelta(days=1) if t.day > 1 else t   # same month (or same day on the 1st)
    raises("LIMIT_REACHED", p.rpc, "record_activity", c, aid, idem(), other, J({}))
    row = [x for x in p.rpc("get_child_day", c, None)["activities"] if x["id"] == str(aid)][0]
    assert row["approved"] == 1 and row["frequency_label"] == "شهري"


def test_event_activity_outside_daily_completion(fam):
    p, k, t = fam["parent"], fam["kids"], fam["today"]
    c = k["حمزة"]
    before = admin("select app.day_scheduled_count(%s, %s)", c, t)[0][0]
    aid = _new_activity(p, [c], {"kind": "occasional", "period": "event", "max_per_period": 2,
                                 "parent_assisted": True})
    assert admin("select app.day_scheduled_count(%s, %s)", c, t)[0][0] == before
    for _ in range(2):
        p.rpc("record_activity", c, aid, idem(), t, J({}))
    raises("LIMIT_REACHED", p.rpc, "record_activity", c, aid, idem(), t, J({}))
    p.rpc("record_activity", c, aid, idem(), t - dt.timedelta(days=1), J({}))   # a new day is a new window
    row = [x for x in p.rpc("get_child_day", c, None)["activities"] if x["id"] == str(aid)][0]
    assert row["approved"] == 2 and row["parent_assisted"] is True


def test_reward_catalog_fields(fam):
    p = fam["parent"]
    rid = p.rpc("upsert_reward", None, J({"name": "رحلة", "cost": 80000, "category": "مكافآت الأحلام",
                                          "value_qar": None, "pricing_mode": "fixed", "is_savings_goal": True,
                                          "max_per_child": 1}))
    row = p.q("select category, pricing_mode, is_savings_goal, max_per_child from rewards where id=%s", rid)[0]
    assert row == ("مكافآت الأحلام", "fixed", True, 1)
    p.rpc("upsert_reward", rid, J({"name": "رحلة", "value_qar": 25, "pricing_mode": "cash"}))
    row = p.q("select category, pricing_mode, value_qar from rewards where id=%s", rid)[0]
    assert row[0] == "مكافآت الأحلام" and row[1] == "cash" and float(row[2]) == 25


def test_bulk_hide_and_archive_rewards(fam):
    p, k = fam["parent"], fam["kids"]
    ids = [fam["rewards"]["ice_cream"], fam["rewards"]["new_toy"]]
    p.rpc("set_child_goal", k["مريم"], ids[0])
    assert p.rpc("set_rewards_active", ids, False) == 2
    assert p.q("select count(*) from rewards where id = any(%s) and is_active", ids)[0][0] == 0
    assert p.q("select count(*) from child_goals where reward_id = any(%s)", ids)[0][0] == 0
    dev = pair(p, [k["حمزة"]])
    raises("FORBIDDEN", dev.rpc, "set_rewards_active", ids, True)
    assert p.rpc("set_rewards_active", ids, True) == 2
    assert p.rpc("archive_rewards", [ids[1]]) == 1
    assert p.q("select archived_at is not null from rewards where id=%s", ids[1])[0][0]
