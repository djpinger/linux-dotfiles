import { div } from "gpui-kit";
import { h_flex, v_flex } from "gpui-base";
import { appHome, exec, run, spaces } from "herdr";
import { mark } from "./agents.js";

// A third sidebar section fed by an executable at <herdr home>/sidebar-feed (not part of
// this mod, so each machine brings its own, or none). It prints JSON:
//   { "title": "...", "items": [{ "id", "label", "detail"?, "status": "blocked"|"working"|"done"|"idle",
//     "open"?: { "space", "name", "argv", "folder"? } }] }
// "open" says what a click runs: a tab named `name` in the space named `space`, reused if open.
// Without a feed the block hides itself.
export const FEED_BLOCK = { id: "feed" };
const EVERY_MS = 15000;
const order = { blocked: 0, working: 1, done: 2, idle: 3 };

export class FeedList {
  constructor(cx, persist) {
    this.data = null;
    this.error = null;
    this.shown = null;
    if (!persist) return;
    cx.timer.every(EVERY_MS, cx => this.refresh(cx));
    this.refresh(cx);
  }

  setShown(shown) {
    if (this.shown === shown) return;
    this.shown = shown;
    run(shown ? "layout.show" : "layout.hide", FEED_BLOCK);
  }

  refresh(cx) {
    if (this.busy) return;
    this.busy = true;
    cx.spawn(async cx => {
      try {
        const r = await exec(`${appHome()}/sidebar-feed`, [], { timeout: 20000 });
        const parsed = JSON.parse(r.stdout || "null");
        if (!parsed || !Array.isArray(parsed.items)) throw new Error((r.stderr || "feed printed no items").trim());
        this.data = parsed;
        this.error = null;
        this.setShown(true);
      } catch (e) {
        if (/no such file|not found|ENOENT|cannot start|failed to start/i.test(String(e?.message ?? e))) {
          this.data = null;
          this.setShown(false);
        } else {
          this.error = String(e?.message ?? e).split("\n")[0].slice(0, 200);
        }
      } finally {
        this.busy = false;
        cx.notify();
      }
    });
  }

  title() { return this.data?.title || "Feed"; }
  items() {
    return [...(this.data?.items ?? [])].sort((a, b) => (order[a.status] ?? 9) - (order[b.status] ?? 9));
  }
  needs() { return this.items().filter(i => i.status === "blocked").length; }

  open(item) {
    const o = item.open;
    if (!o?.space || !o?.name || !Array.isArray(o.argv)) return;
    const space = spaces().find(s => s.name === o.space && !s.machine);
    if (!space) {
      run("space.new", { name: o.space, tab: o.name, argv: o.argv, folder: o.folder, focus: true });
      return;
    }
    const tab = space.tabs.find(t => t.name === o.name);
    run("space.select", { id: space.id });
    if (tab) run("tab.select", { id: tab.id });
    else run("tab.new", { name: o.name, space: space.id, argv: o.argv, folder: o.folder });
  }

  row(t, item, narrow) {
    const tip = [item.label, item.detail].filter(Boolean).join(" · ");
    const base = h_flex().id(`feed-${item.id}`).rounded(7).flex_none().cursor_pointer()
      .hover(s => s.bg(t.hover)).tooltip(tip).on_click(() => this.open(item));
    if (narrow) return base.h(26).justify_center().items_center().child(mark(t, item.status, true));
    const twoLine = Boolean(item.detail);
    return base.h(twoLine ? 46 : 30).px(8).items_center().gap(7)
      .child(div().flex_none().child(mark(t, item.status, true)))
      .child(v_flex().flex_1().min_w(0).justify_center()
        .child(div().min_w(0).truncate().text_color(item.status === "idle" ? t.muted : t.foreground).child(item.label))
        .when(twoLine, el => el.child(div().min_w(0).truncate().text_size(11.5).text_color(t.dim).child(item.detail))));
  }

  rows(t, narrow) {
    if (this.error && !this.data) return [div().px(16).text_size(12).text_color(t.dim).child(this.error)];
    const list = this.items();
    if (!list.length) return narrow ? [] : [div().px(16).text_size(12).text_color(t.dim).child("Nothing here right now.")];
    return list.map(item => this.row(t, item, narrow));
  }
}
