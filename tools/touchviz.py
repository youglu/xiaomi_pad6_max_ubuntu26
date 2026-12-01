#!/usr/bin/env python3
# 触摸坐标可视化：全屏窗口画四角标记与中心点，触摸时在系统实际收到的位置画红叉并打印
import sys
import gi

gi.require_version("Gtk", "4.0")
gi.require_foreign("cairo")
from gi.repository import Gtk, GLib, Gdk  # noqa: E402

points = []


def draw(area, cr, w, h):
    cr.set_source_rgb(0.08, 0.08, 0.08)
    cr.paint()

    # 四角 240x240 标记
    m = 240
    corners = [(0, 0, "A"), (w - m, 0, "B"), (0, h - m, "C"), (w - m, h - m, "D")]
    for (x, y, label) in corners:
        cr.set_source_rgb(0.15, 0.45, 0.95)
        cr.rectangle(x, y, m, m)
        cr.fill()
        cr.set_source_rgb(1, 1, 1)
        cr.select_font_face("Sans", 0, 1)
        cr.set_font_size(110)
        cr.move_to(x + m / 2 - 35, y + m / 2 + 38)
        cr.show_text(label)

    # 中心十字
    cr.set_source_rgb(0.2, 0.9, 0.2)
    cr.set_line_width(6)
    cr.move_to(w / 2 - 120, h / 2)
    cr.line_to(w / 2 + 120, h / 2)
    cr.move_to(w / 2, h / 2 - 120)
    cr.line_to(w / 2, h / 2 + 120)
    cr.stroke()

    # 每次触摸的红叉
    cr.select_font_face("Sans", 0, 0)
    cr.set_font_size(46)
    for (x, y) in points[-12:]:
        cr.set_source_rgb(1, 0.1, 0.1)
        cr.set_line_width(7)
        cr.move_to(x - 45, y - 45)
        cr.line_to(x + 45, y + 45)
        cr.move_to(x - 45, y + 45)
        cr.line_to(x + 45, y - 45)
        cr.stroke()
        cr.move_to(x + 55, y - 45)
        cr.show_text("%d,%d" % (x, y))


def on_press(gesture, n_press, x, y):
    points.append((x, y))
    print("PRESS %.1f %.1f (logical)" % (x, y), flush=True)
    area.queue_draw()


def on_motion(ctrl, x, y):
    points.append((x, y))
    print("MOTION %.1f %.1f (logical)" % (x, y), flush=True)
    area.queue_draw()


def on_key(ctrl, keyval, keycode, state):
    if keyval == Gdk.KEY_Escape:
        app.quit()
        return True
    return False


def on_activate(app):
    global area
    win = Gtk.ApplicationWindow(application=app)
    win.set_decorated(False)
    area = Gtk.DrawingArea()
    area.set_draw_func(draw)
    win.set_child(area)

    click = Gtk.GestureClick()
    click.connect("pressed", on_press)
    area.add_controller(click)

    motion = Gtk.EventControllerMotion()
    motion.connect("motion", on_motion)
    area.add_controller(motion)

    key = Gtk.EventControllerKey()
    key.connect("key-pressed", on_key)
    area.add_controller(key)

    def report():
        mon = Gdk.Display.get_default().get_monitors().get_item(0)
        print("window area %dx%d monitor %dx%d scale %f" %
              (area.get_width(), area.get_height(),
               mon.get_geometry().width, mon.get_geometry().height,
               mon.get_scale_factor()), flush=True)
        return False

    win.present()
    win.fullscreen()
    GLib.timeout_add_seconds(2, report)
    GLib.timeout_add_seconds(180, lambda: (app.quit(), False)[1])


app = Gtk.Application(application_id="org.yudi.TouchViz")
app.connect("activate", on_activate)
sys.exit(app.run(sys.argv))
