import QtQuick
import QtTest
import "../Actions.js" as Actions

// Runs in the shell's own JavaScript engine, which is stricter about RegExp
// flags than Node: it rejects `s`, `d`, and `v`. tests/actions.test.mjs cannot
// see that, so the flag handling is checked here.
TestCase {
    name: "ActionsRegex"

    function test_engine_still_rejects_the_s_flag() {
        // If this starts passing, the emulation in compileRegex can go.
        var threw = false
        try { new RegExp("a.b", "s") } catch (e) { threw = true }
        verify(threw, "this engine now accepts the s flag")
    }

    function test_inline_dotall_matches_across_line_breaks() {
        // The pattern of the approved Google Translate extension.
        var pattern = "(?s)^.{1,1900}$"
        verify(Actions.applyRegex(pattern, "hello").ok)
        verify(Actions.applyRegex(pattern, "first line\nsecond line").ok)
        verify(Actions.applyRegex(pattern, "carriage\r\nreturn").ok)
        verify(!Actions.applyRegex(pattern, "").ok)
        verify(!Actions.applyRegex(pattern, "x".repeat(1901)).ok)
    }

    function test_dotall_flag_on_a_regex_object() {
        verify(Actions.applyRegex({ source: "a.b", flags: "s" }, "a\nb").ok)
        verify(Actions.applyRegex({ source: "a.b", flags: "gis" }, "A\nB").ok)
        compare(Actions.applyRegex({ source: "(a).(b)", flags: "s" }, "a\nb").result, ["a\nb", "a", "b"])
    }

    function test_without_dotall_a_dot_still_stops_at_a_line_break() {
        verify(!Actions.applyRegex("^a.b$", "a\nb").ok)
        verify(Actions.applyRegex("^a.b$", "a-b").ok)
    }

    function test_literal_dots_stay_literal_under_dotall() {
        verify(Actions.applyRegex("(?s)^a\\.b$", "a.b").ok)
        verify(!Actions.applyRegex("(?s)^a\\.b$", "a\nb").ok)
        verify(Actions.applyRegex("(?s)^a[.]b$", "a.b").ok)
        verify(!Actions.applyRegex("(?s)^a[.]b$", "a\nb").ok)
        verify(!Actions.applyRegex("(?s)^a[.x]b$", "a-b").ok)
        // An escaped backslash before a dot leaves the dot live.
        verify(Actions.applyRegex("(?s)^a\\\\.b$", "a\\\nb").ok)
        // A bracket that closes the class puts the next dot back in play.
        verify(Actions.applyRegex("(?s)^[ab].c$", "a\nc").ok)
    }

    function test_dotall_with_the_unicode_flag() {
        verify(Actions.applyRegex({ source: "^a.b$", flags: "su" }, "a\nb").ok)
        // One astral character is one "any character", not two halves.
        verify(Actions.applyRegex({ source: "^.$", flags: "su" }, "\uD83D\uDE00").ok)
    }

    function test_result_text_keeps_lines_and_counts_every_line_break() {
        // Also in tests/actions.test.mjs. Repeated here because this
        // engine's regular expressions differ from Node's.
        compare(Actions.truncateResult("a\n\n\n b \n c "), "a\n\nb\nc")
        compare(Actions.truncateResult("a\r\nb\rc\u2028d\u2029e"), "a\nb\nc\nd\ne")
        compare(Actions.truncateResult("x".repeat(2500)).length, 2000)
    }

    function test_indices_flag_is_dropped_and_unknown_flags_hide_the_action() {
        verify(Actions.applyRegex({ source: "a", flags: "d" }, "a").ok)
        var hidden = Actions.applyRegex({ source: "a", flags: "v" }, "a")
        verify(!hidden.ok)
        compare(hidden.result, null)
    }
}
