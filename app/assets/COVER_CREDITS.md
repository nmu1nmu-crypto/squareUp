# Default group cover photos

When a group has no photo of its own, squareUp shows a stock photo for the
group's type. All of them except Home and Couple come from [Unsplash](https://unsplash.com)
and are used under the [Unsplash License](https://unsplash.com/license), which allows
free commercial use in apps without asking permission. Credit is not required
but we give it anyway.

| Type | Photo | Photographer |
| --- | --- | --- |
| Trip | [Manarola, Italy](https://unsplash.com/photos/manarola-italy-rknrvCrfS1k) | Jack Ward |
| Home | Dark rustic bedroom (supplied by the app owner, not from Unsplash) | n/a |
| Couple | Red hearts (supplied by the app owner, not from Unsplash) | n/a |
| Friends | [Friends at an outdoor café](https://unsplash.com/photos/friends-enjoying-food-and-drinks-at-an-outdoor-cafe-table-NfO0dUwM-iE) | Andrii Solok |
| Sport | [Golf course seen from the green](https://unsplash.com/photos/a-view-of-a-golf-course-from-the-green-RI5g7U0kwpM) | Bryce Wendler |
| Padel | [Padel rackets and balls on court](https://unsplash.com/photos/padel-rackets-and-balls-on-court-wLAtpQ53Pfw) | Sergio Contreras |
| Other | [Picnic with croissants](https://unsplash.com/photos/picnic-with-croissants-and-donuts-VgItkeIq6Ek) | Svetlana Kuznetsova |

The list the download script reads is `tool/covers.tsv`; to swap a photo,
change its row and run `tool/fetch_covers.sh` from `app/` (needs network
access to unsplash.com and images.unsplash.com).
Only use photos marked "Free to use under the Unsplash License", never
Unsplash+ ones.
