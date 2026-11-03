"""python3 -m unittest test_checks   (from tools/training_data)"""
import json
import unittest

import checks
import export_logged


def week(n_days=4, n_ex=5, **ex):
    e = dict({'sets': 3, 'reps': '8-10', 'weight': 40.0, 'restTime': 90, 'muscleGroup': 'Chest'}, **ex)
    return {'days': {d: {'routineName': 'Push', 'category': 'Chest', 'description': 'x',
                         'exercises': [dict(e, name=f'Move {d} {i}') for i in range(n_ex)]}
                     for d in checks.DAYS[:n_days]}}


def schedule(meals=5, kcal=500, prot=30, **top):
    return dict({'totalCalories': meals * kcal, 'totalProtein': meals * prot, 'note': 'x',
                 'meals': [{'name': f'M{i}', 'time': f'{8 + 3 * i}:00', 'items': 'eggs and bread',
                            'calories': kcal, 'protein': prot} for i in range(meals)]}, **top)


def analysis(**top):
    return dict({'summary': 'good week', 'score': 72,
                 'insights': [{'id': f'i{i}', 'title': 't', 'body': 'b', 'category': 'link', 'severity': 'info'}
                              for i in range(2)],
                 'alerts': [],
                 'suggestions': [{'id': 's1', 'type': 'nutrition', 'title': 't', 'reason': 'r', 'advice': 'a'}]},
                **top)


def run(task, answer, prompt='x'):
    return checks.check(task, [{'role': 'user', 'content': prompt}], json.dumps(answer, ensure_ascii=False))


class Checks(unittest.TestCase):
    def test_week_plans(self):
        self.assertTrue(run('tracking_plan', week())[0])
        self.assertFalse(run('tracking_plan', week(n_days=2))[0])            # 3-6 days
        self.assertFalse(run('tracking_plan', week(n_ex=8))[0])              # 4-6 a day
        self.assertTrue(run('tracking_plan_adjust', week(n_days=2, n_ex=8))[0])
        self.assertFalse(run('tracking_plan', week(sets=9))[0])
        self.assertFalse(run('tracking_plan', week(reps='lots'))[0])
        bad = week()
        bad['days']['XYZ'] = bad['days'].pop('MON')
        self.assertFalse(run('tracking_plan', bad)[0])

    def test_meal_schedules(self):
        self.assertTrue(run('tracking_meals', schedule())[0])
        self.assertFalse(run('tracking_meals', schedule(meals=3))[0])
        self.assertFalse(run('tracking_meals', schedule(totalCalories=4000))[0])  # meals add to 2500
        self.assertTrue(run('tracking_meals_adjust', schedule())[0])

    def test_analysis(self):
        self.assertTrue(run('tracking_analysis', analysis())[0])
        self.assertFalse(run('tracking_analysis', analysis(score=140))[0])
        self.assertFalse(run('tracking_analysis', analysis(insights=[]))[0])
        swap = {'id': 's1', 'type': 'exercise_swap', 'title': 't', 'reason': 'r',
                'oldExerciseName': 'Leg Press', 'newExercise': {'name': 'Hack Squat'}}
        self.assertFalse(run('tracking_analysis', analysis(suggestions=[swap]))[0])  # no plan in the prompt
        self.assertTrue(run('tracking_analysis', analysis(suggestions=[swap]),
                            'CURRENT WEEKLY PLAN:\n- MON: Legs [Leg Press]')[0])

    def test_arabic_asked_arabic_given(self):
        ar = "\nLANGUAGE INSTRUCTION: The user's app is set to Arabic."
        self.assertFalse(run('tracking_meals', schedule(), ar)[0])
        self.assertTrue(run('tracking_meals', schedule(note='خطة'), ar)[0])
        self.assertFalse(checks.check('chat', [{'role': 'system', 'content': ar}], 'Hello!')[0])
        self.assertTrue(checks.check('chat', [{'role': 'system', 'content': ar}], 'أهلين!')[0])

    def test_json_in_a_fence_and_broken(self):
        self.assertIsNotNone(checks.parse_json('```json\n{"a": 1}\n```'))
        self.assertIsNone(checks.parse_json('{"a": '))
        self.assertEqual(run('tracking_meals', 'not json')[1], ['no JSON'])
        self.assertFalse(checks.check('nope', [], '{}')[0])

    def test_training_row(self):
        r = checks.training_row([{'role': 'user', 'content': 'q'}], 'a')
        self.assertEqual(r, {'messages': [{'role': 'user', 'content': 'q'}, {'role': 'assistant', 'content': 'a'}]})


class Export(unittest.TestCase):
    def test_firestore_values(self):
        doc = {'mapValue': {'fields': {
            'task': {'stringValue': 'chat'}, 'n': {'integerValue': '3'},
            'messages': {'arrayValue': {'values': [{'mapValue': {'fields': {
                'role': {'stringValue': 'user'}, 'content': {'stringValue': 'hi'}}}}]}}}}}
        self.assertEqual(export_logged.value(doc),
                         {'task': 'chat', 'n': 3, 'messages': [{'role': 'user', 'content': 'hi'}]})

    def test_player_key_matches_the_server(self):
        # functions/training_log.js playerKey("uid-123")
        import hashlib
        self.assertEqual(export_logged.player_key('uid-123'),
                         hashlib.sha256(b'nexus-training|uid-123').hexdigest()[:16])


if __name__ == '__main__':
    unittest.main()
