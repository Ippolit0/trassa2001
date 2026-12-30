#!/usr/bin/env python3
"""Автотест экономики «Трасса 2001» (GDD §9).

Симулирует 30 рейсов случайного жадного игрока (берёт самый выгодный рейс,
иногда спорит, почти не следит за износом) и проверяет инварианты:
  I1: нет банкротства (money < 0) в первые 3 рейса;
  I2: за 10 рейсов деньги не «убегают» выше 150 000 ₽ (нет поломки баланса);
  I3: средний профит рейса положительный, но не выше 85% средней цены рейса
      (расходы должны ощутимо съедать выручку — не «бесплатные деньги»).

Запуск: python3 docs/economy_test.py
"""
import random
import statistics
import sys

BASE_PER_KM = 48.0
CLASS_MULT = [1.0, 1.5, 2.3]
STAKE_SHARE = 0.2

TRUCK = {"fuel_100km": 19.0, "payload_t": 4.5, "wear_resist": 1.3}
ROUTE_KM = (10, 60)          # достижимые дистанции <= 2 перегонов
FUEL_PRICE = (27.5, 33.0)
WEAR_REPAIR_PER_KM = 15.0    # амортизация ремонтов, ₽/км
FINE_PROB = 0.08             # шанс штрафа за рейс
FINE_MEAN = 1200.0
BET_PROB = 0.3


def run(seed: int, trips: int = 30) -> dict:
    random.seed(seed)
    money = 15000
    rep = 0
    bankrupted_at = None
    profits = []
    history = []
    for t in range(trips):
        km = random.uniform(*ROUTE_KM)
        cls = random.choice([0, 1, 2])
        jitter = random.uniform(0.9, 1.15)
        price = int(BASE_PER_KM * km * CLASS_MULT[cls] * (1.0 + rep * 0.004) * jitter)
        fuel_cost = km * TRUCK["fuel_100km"] / 100.0 * random.uniform(*FUEL_PRICE)
        wear_cost = km * WEAR_REPAIR_PER_KM / TRUCK["wear_resist"]
        profit = price - fuel_cost - wear_cost
        bet = random.random() < BET_PROB and TRUCK["payload_t"] >= 6.0
        if bet:
            stake = int(price * STAKE_SHARE)
            profit -= stake
            if random.random() < 0.5:       # шанс выиграть спор ~50%
                profit += stake + int(price * 0.5)
        if random.random() < FINE_PROB:
            profit -= random.expovariate(1.0 / FINE_MEAN)
        money += int(profit)
        profits.append(profit)
        history.append(money)
        rep = min(rep + 1, 100)
        if money < 0 and bankrupted_at is None:
            bankrupted_at = t + 1
    return {
        "money_end": money,
        "money_min": min(history),
        "bankrupted_at": bankrupted_at,
        "mean_profit": statistics.mean(profits),
        "max_money_after_10": max(history[:10]),
    }


def main() -> int:
    failures = []
    samples = [run(s) for s in range(200)]
    for r in samples:
        if r["bankrupted_at"] is not None and r["bankrupted_at"] <= 3:
            failures.append(("I1", r))
        if r["max_money_after_10"] > 150_000:
            failures.append(("I2", r))
    mean_profit = statistics.mean(r["mean_profit"] for r in samples)
    # Ожидаемая средняя цена рейса: 35 км, средний класс груза (мульт 1.6).
    mean_price = BASE_PER_KM * 35.0 * statistics.mean(CLASS_MULT)
    if mean_profit <= 0 or mean_profit > mean_price * 0.85:
        failures.append(("I3", {"mean_profit": mean_profit}))

    print(f"Симуляций: {len(samples)}")
    print(f"Медиана конечных денег: {statistics.median(r['money_end'] for r in samples):.0f} ₽")
    print(f"Средний профит рейса: {mean_profit:.0f} ₽")
    print(f"Банкротств в первые 3 рейса: {sum(1 for r in samples if r['bankrupted_at'] and r['bankrupted_at'] <= 3)}")
    if failures:
        print(f"ПРОВАЛЫ: {len(failures)}; первые 3: {failures[:3]}")
        return 1
    print("Все инварианты выполнены.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
