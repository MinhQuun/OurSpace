class PlacesReviewsCases:
    def test_m03_review_attribution_and_visible_averages(self):
        place = self.place()
        self.write('grant', id=place, version=1, role='viewer', confirmed=True)
        visit = self.write('visit', place=place, date='2026-12-01',
                           visibility='shared', role='viewer', confirmed=True, proposePartner=True)
        self.write('visit.respond', 'b', id=visit, version=2, state='confirmed')
        for rating in (0, 5.3, 2.3):
            self.deny(self.write, 'review', visit=visit, overall=rating)
        a = self.write('review', visit=visit, overall=4.5, notes='A')
        b = self.write('review', 'b', visit=visit, overall=4, aspects={'experience': 4.5})
        read = lambda who='a': self.read(who, view='reviews', visit=visit)
        self.assertEqual((read()['count'], read()['average']), (1, 4.5))
        self.assertEqual((read('b')['count'], read('b')['average']), (1, 4))
        self.deny(self.write, 'review', 'b', id=a, visit=visit, version=1, overall=5)
        self.write('review.grant', id=a, visit=visit, version=1, role='viewer', confirmed=True,
                   space=self.space, recipient=self.b)
        self.write('review.grant', 'b', id=b, visit=visit, version=1, role='viewer',
                   confirmed=True, space=self.space, recipient=self.a)
        self.assertEqual((read()['count'], read()['average']), (2, 4.25))
        self.assertEqual((read('b')['count'], read('b')['average']), (2, 4.25))
        self.write('review', id=a, visit=visit, version=2, overall=5, notes='Updated')
        self.assertEqual(read()['average'], 4.5)
        self.assertEqual(next(r for r in read()['reviews'] if r['id']==a)['history'][0]['overall'], 4.5)
        self.assertEqual(next(r for r in read('b')['reviews'] if r['id']==a)['history'], [])
        self.assertEqual(self.query(f"SELECT count(*) FROM food_places.visit_review_revisions WHERE review_id='{a}'"), '1')
        self.write('review.revoke', id=a, visit=visit, version=3,
                   grant=next(r['grant']['id'] for r in read()['reviews'] if r['id']==a), confirmed=True)
        self.assertEqual(read('b')['count'], 1)
        self.assertEqual(self.read(view='reviews', place=place)['visitCount'], 1)
        self.write('visit.delete', id=visit, version=3, confirmed=True)
        self.assertEqual(self.read(view='reviews', place=place)['count'], 0)
