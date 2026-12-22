# Default group cover photos

When a group has no photo of its own, squareUp365 shows the bundled cover for the
group's type from `assets/covers/<kind>.jpg` (falling back to drawn art if a
file is missing).

All seven images (trip, home, couple = Dinner, friends, sport, padel, other) were
supplied by the app owner, except `friends.jpg`, which was AI-generated for
squareUp365. None come from a stock library, so no third-party attribution is
needed. To swap one, replace the file with a landscape JPEG at least ~1200 px
wide and keep anything important near the centre, because small thumbnails
crop to a centred square.

## Sport covers

Sport groups pick a sport, and each sport has its own cover in
`assets/covers/sports/<sport>.jpg` (Golf reuses `sport.jpg`, Padel reuses
`padel.jpg`). These come from [Unsplash](https://unsplash.com) and are used
under the [Unsplash License](https://unsplash.com/license), which allows free
commercial use in apps without asking permission or giving credit. Downloaded
1200 x 750 from images.unsplash.com:

| Sport | Unsplash photo |
| --- | --- |
| Football | photo-1574629810360-7efbbe195018 |
| Tennis | photo-1554068865-24cecd4e34b8 |
| Running | photo-1552674605-db6ffd4facb5 |
| Gym | photo-1534438327276-14e5300c3a48 |
| Cycling | photo-1517649763962-0c623066013b |
| Skiing | photo-1551698618-1dfe5d97d256 |
| Baseball | photo-1529768167801-9173d94c2a42 |
| Basketball | photo-1494199505258-5f95387f933c |
| Swimming | photo-1519315901367-f34ff9154487 |
| Cricket | photo-1540747913346-19e32dc3e97e |
| Other sport | photo-1431324155629-1a6deb1dec8d |

Image address: `https://images.unsplash.com/<photo id>?w=1200&ar=16:10&fit=crop`.
