import json
import unittest
from uuid import UUID
from delivery_report import describe, report

START = 'shortcut_down recording_ready release file_closed asr_complete '
END = 'target_validation_started ax_write_attempted ax_write_verified'


def trace(events, n=1):
    return [f'A1LAB1,{UUID(int=n)},{key},{i*100}\n' for i,key in enumerate(events.split())]


class DeliveryReportTests(unittest.TestCase):
    def test_direct(self):
        result = report(trace(START + END))
        metric = result['release_to_verified_ms']['direct_dictation']
        self.assertEqual(metric, {'n': 1, 'median_ms': 500, 'p95_ms': 500})

    def test_separate_approval_and_edit(self):
        edit = START.replace('recording_ready', 'editing_selection recording_ready')
        data = trace(START+'confirmation_wait '+END) + trace(edit+'confirmation_wait '+END, 2)
        metrics = report(data)['release_to_verified_ms']
        self.assertEqual(metrics['direct_dictation']['n'], 0)
        self.assertEqual(metrics['reviewed_dictation']['n'], 1)
        self.assertEqual(metrics['edit']['n'], 1)

    def test_paste_and_failures_stay_visible(self):
        data = []
        for i, end in enumerate(['paste_attempted paste_unverified', 'draft_presented failed',
                                 'cancelled', 'no_speech', 'failed', '']):
            data.extend(trace(START+end,i))
        result = report(data)
        self.assertEqual(result['counts']['direct_dictation'], dict(released=6, unverified_paste=1,
                         draft_presented=1, cancelled=1, no_speech=1, failed=1, incomplete=1))
        self.assertIsNone(result['release_to_verified_ms']['direct_dictation']['p95_ms'])

    def test_no_content_or_session_id(self):
        result = json.dumps(report(['private text']+trace(START+END)))
        self.assertNotIn('private', result)
        self.assertNotIn(str(UUID(int=1)), result)

    def test_incomplete_start(self):
        self.assertEqual(report(trace('shortcut_down'))['counts']['no_release']['traces'], 1)

    def test_percentile(self):
        self.assertEqual(describe([1,2,100,3,4])['p95_ms'], 80.8)

    def test_bad_records(self):
        for bad in [[], trace(START+'release'),trace(START+'ax_write_verified'),
                    trace(START+'paste_attempted '+END),trace(START+'paste_unverified'),
                    ['A1LAB1,foo,bad,12'],list(reversed(trace(START)))]:
            with self.assertRaises(ValueError):
                report(bad)


if __name__ == '__main__':
    unittest.main()
