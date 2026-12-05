import { div } from "gpui-kit";

const read = (key) => {
  const saved = Number(localStorage.getItem(key));
  return Number.isFinite(saved) && saved > 0 ? saved : null;
};

export class Split {
  constructor(key, { min, grows }) {
    this.key = key;
    this.min = min;
    this.grows = grows;
    this.size = read(key);
    this.drag = null;
  }

  press(event, cx, current, room) {
    cx.stop_propagation();
    if (event.click_count === 2) {
      this.drag = null;
      this.size = null;
      localStorage.removeItem(this.key);
    } else {
      this.drag = { y: event.position.y, from: current, max: Math.max(this.min, current + room), moved: false };
    }
    cx.notify();
  }

  move(event, cx) {
    if (!this.drag) return;
    if (event.pressed_button !== "left") return this.release(cx);
    const travel = (event.position.y - this.drag.y) * (this.grows === "down" ? 1 : -1);
    if (!this.drag.moved && Math.abs(travel) < 2) return;
    this.drag.moved = true;
    const next = Math.round(Math.min(this.drag.max, Math.max(this.min, this.drag.from + travel)));
    if (next === this.size) return;
    this.size = next;
    cx.notify();
  }

  release(cx) {
    if (!this.drag) return;
    if (this.drag.moved) localStorage.setItem(this.key, String(this.size));
    this.drag = null;
    cx.notify();
  }

  handle(t, id, onPress) {
    const active = this.drag !== null;
    return div().id(id).h(9).w_full().flex_none().relative().flex().items_center().justify_center()
      .cursor_row_resize()
      .tooltip("Drag to resize · double-click to reset")
      .hover((s) => s.bg(t.hover))
      .when(active, (el) => el.bg(t.hover))
      .on_mouse_down("left", onPress)
      .child(div().absolute().left(0).right(0).top(4).h(1).bg(t.border))
      .child(div().relative().w(36).h(3).rounded(2).bg(active ? t.accent : t.dim));
  }
}
