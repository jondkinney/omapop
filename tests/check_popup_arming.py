#!/usr/bin/env python3
"""Check that Close and Copy stay anchored when the bar grows.

The compositor-side hit test is armed with the rectangle the popup reports. A
dynamic extension adds its button a moment after the bar is shown; if the
wider bar is never reported, a click on that last button counts as a click
outside the bar and dismisses it.

Needs a Wayland session and shows the real popup for about a second, so run it
in a private compositor (for example a headless sway) rather than on a desktop
in use.
"""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

SHELL = '''import QtQuick
import QtTest
import Quickshell
ShellRoot {
    id: testRoot
    property var pop: null
    property var reports: []
    property string first: ""
    property var initialCenters: []
    property int dismissals: 0
    property int actions: 0
    TestCase { id: test; when: false }
    function rect() {
        var r = pop.cardRect()
        return [Math.round(pop.margins.left + r.x), Math.round(pop.margins.top + r.y), Math.round(r.w), Math.round(r.h)].join(" ")
    }
    function buttons(count) {
        var list = [{ title: "Copy", showAs: "text", textLabel: "Copy" }]
        for (var i = 1; i < count; i++)
            list.push({ id: "button" + i, title: "Button " + i, glyph: "\\u{F0349}" })
        return list
    }
    function centers() {
        var close = test.findChild(pop.contentItem, "closeMenu")
        var row = close.parent
        var card = row.parent.parent
        function center(button) {
            return pop.margins.left + pop.cardRect().x + button.mapToItem(card, button.width / 2, 0).x
        }
        for (var button of row.children)
            if (button.index === 0)
                return [center(close), center(button)]
        return []
    }
    function finish(report) {
        console.log("OMAPOP_ARMING " + JSON.stringify(report))
        Qt.quit()
    }
    Component.onCompleted: {
        var component = Qt.createComponent(%s)
        if (component.status !== Component.Ready)
            return finish({ error: component.errorString() })
        pop = component.createObject(testRoot)
        if (!pop)
            return finish({ error: "could not create the popup" })
        pop.geometryReady.connect(function () { testRoot.reports.push(testRoot.rect()) })
        pop.dismissRequested.connect(function () { testRoot.dismissals++ })
        pop.buttonClicked.connect(function () { testRoot.actions++ })
        pop.present(Quickshell.screens[0], 600, 400, true, buttons(6), false, 0)
        grow.start()
    }
    // The late button: the same bar presented again with one more, as soon
    // after the first as a dynamic extension answers. Presented later than
    // this (400 ms), the row has been laid out and the first report is right.
    Timer {
        id: grow
        interval: 80
        onTriggered: {
            testRoot.first = testRoot.rect()
            testRoot.initialCenters = testRoot.centers()
            testRoot.pop.present(Quickshell.screens[0], 600, 400, true, testRoot.buttons(7), false, 0)
            settle.start()
        }
    }
    Timer {
        id: settle
        interval: 600
        onTriggered: {
            var close = test.findChild(testRoot.pop.contentItem, "closeMenu")
            if (!close || !close.visible || testRoot.pop.buttons.length !== 7)
                return testRoot.finish({ error: "Expected seven actions and a separate close button" })
            testRoot.pop.hoveredTitle = "An extension name longer than the entire row of actions"
            var hovered = testRoot.centers()
            testRoot.pop.hoveredTitle = ""
            test.mouseClick(close)
            if (testRoot.dismissals !== 1 || testRoot.actions)
                return testRoot.finish({ error: "Close must dismiss once without running an action" })
            testRoot.finish({ first: testRoot.first, final: testRoot.rect(),
                before: testRoot.initialCenters, after: testRoot.centers(), hovered: hovered,
                reported: testRoot.reports.length ? testRoot.reports[testRoot.reports.length - 1] : "" })
        }
    }
}
'''


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--plugin-dir', type=Path, default=Path(__file__).resolve().parents[1])
    args = parser.parse_args()
    if not os.environ.get('WAYLAND_DISPLAY'):
        parser.error('Run this check in a Wayland session; the offscreen backend cannot load PanelWindow')
    popup = (args.plugin_dir.resolve() / 'Popup.qml').as_uri()
    shell = Path(os.environ.get('OMARCHY_PATH', '/usr/share/omarchy')) / 'shell'
    with tempfile.TemporaryDirectory(prefix='omapop-popup-arming-') as directory:
        root = Path(directory)
        imports = root / 'imports'
        imports.mkdir()
        (imports / 'qs').symlink_to(shell, target_is_directory=True)
        config = root / 'shell.qml'
        config.write_text(SHELL % json.dumps(popup))
        env = dict(os.environ, QT_QPA_PLATFORM='wayland', QT_QPA_PLATFORMTHEME='basic',
                   QT_QUICK_BACKEND='software', QML_IMPORT_PATH=str(imports))
        try:
            result = subprocess.run(['qs', '--no-color', '-p', str(config)], env=env,
                                    text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=15)
        except subprocess.TimeoutExpired as error:
            print((error.stdout or b'').decode('utf-8', 'replace'))
            print('Popup arming check timed out')
            return 1
    match = re.search(r'OMAPOP_ARMING (\{[^\n]+\})', result.stdout)
    report = json.loads(match[1]) if match else {}
    print('OMAPOP_ARMING', json.dumps(report))
    if not report or report.get('error'):
        print(result.stdout, end='')
        return 1
    if report['final'] == report['first']:
        print('The bar did not grow, so the check proves nothing')
        return 1
    if report['reported'] != report['final']:
        print('The last rectangle reported (%s) is not where the bar ended up (%s)' % (report['reported'], report['final']))
        return 1
    if (len(report['before']) != 2 or not report['before'] == report['after'] == report['hovered']
            or report['after'][0] >= report['after'][1] or abs(report['after'][1] - 600) > 0.5):
        print('Close must stay left of Copy and Copy must stay over the selection')
        return 1
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
