import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:squared/src/data/expense_icons.dart';

void main() {
  void expectGuess(String text, String category, IconData icon) {
    final g = guessExpense(text);
    expect(g, isNotNull, reason: text);
    expect(g!.categoryId, category, reason: text);
    expect(g.icon, icon, reason: text);
  }

  test('padel booking is Padel with a racket, not food', () {
    expectGuess(
      'Paid for padel court booking',
      'padel',
      Icons.sports_tennis_rounded,
    );
  });

  test('common descriptions', () {
    expectGuess('Dinner at Dishoom', 'food', Icons.restaurant_rounded);
    expectGuess('Coffees', 'food', Icons.local_cafe_rounded);
    expectGuess('Tesco big shop', 'groceries', Icons.shopping_cart_rounded);
    expectGuess('Uber to airport', 'transport', Icons.local_taxi_rounded);
    expectGuess('Uber Eats', 'food', Icons.delivery_dining_rounded);
    expectGuess('Flights to Athens', 'travel', Icons.flight_rounded);
    expectGuess('Airbnb in Lisbon', 'accommodation', Icons.cottage_rounded);
    expectGuess('Cinema tickets', 'entertainment', Icons.movie_rounded);
    expectGuess('Electricity bill', 'utilities', Icons.bolt_rounded);
    expectGuess('Rent December', 'rent', Icons.home_rounded);
    expectGuess('5 a side pitch', 'sport', Icons.sports_soccer_rounded);
    expectGuess('Car park', 'transport', Icons.local_parking_rounded);
  });

  test('the first thing mentioned wins', () {
    expectGuess('Drinks after padel', 'food', Icons.local_bar_rounded);
    expectGuess('Padel then drinks', 'padel', Icons.sports_tennis_rounded);
  });

  test('whole words only', () {
    expect(guessExpense('Teams'), isNull); // not "tea"
    expect(guessExpense(''), isNull);
    expect(guessExpense('Misc'), isNull);
  });

  test('saved expenses keep their category when the guess disagrees', () {
    expect(expenseIcon('padel', 'Padel court'), Icons.sports_tennis_rounded);
    expect(expenseIcon('sport', 'Tennis court'), Icons.sports_tennis_rounded);
    // Picked Food by hand for a padel description: show the Food icon.
    expect(expenseIcon('food', 'Padel court'), Icons.restaurant_rounded);
  });
}
