#if defined _rankme_match_scoring_included
	#endinput
#endif
#define _rankme_match_scoring_included

#define RANKME_SCORE_MAX 2147483647

float GetRankMeImpactWeight(int tier)
{
	static const float weights[] = {0.25, 1.0, 1.5, 2.0};
	return weights[tier];
}

float ClampRankMePerformance(float score)
{
	if (score < 0.0)
		return 0.0;
	return score > 100.0 ? 100.0 : score;
}

int CalculateRankMePerformance(int rounds, float impact, int damage, int supportRounds, float objectiveUnits, int contributionRounds)
{
	if (rounds == 0)
		return 5000;

	float roundCount = float(rounds);
	float impactScore = ClampRankMePerformance(50.0 + 40.0 * impact / roundCount);
	float damageScore = ClampRankMePerformance(100.0 * float(damage) / (120.0 * roundCount));
	float supportScore = ClampRankMePerformance(50.0 + 100.0 * float(supportRounds) / roundCount);
	float objectiveScore = ClampRankMePerformance(50.0 + 200.0 * objectiveUnits / roundCount);
	float consistencyScore = 100.0 * float(contributionRounds) / roundCount;
	float total = 0.35 * impactScore + 0.25 * damageScore + 0.20 * supportScore + 0.10 * objectiveScore + 0.10 * consistencyScore;
	return RoundToFloor(total * 100.0 + 0.5);
}

int GetRankMeScoreMultiplier(int roundMargin)
{
	if (roundMargin <= 2)
		return 24;
	if (roundMargin >= 11)
		return 36;
	return roundMargin <= 5 ? 30 + 2 * (roundMargin - 5) : 30 + (roundMargin - 5);
}

int RoundRankMeRatio(int numerator, int denominator)
{
	int quotient = numerator / denominator;
	int remainder = numerator % denominator;
	if (remainder > (denominator - 1) / 2)
		return quotient + 1;
	if (remainder < -(denominator / 2))
		return quotient - 1;
	return quotient;
}

bool CalculateRankMeMatchScore(int startScore, int roundMargin, bool won, int performanceHundredths, int &finalScore)
{
	int base = (won ? 80 : -40) * GetRankMeScoreMultiplier(roundMargin);
	int limit = won ? base : -base;
	int change = RoundRankMeRatio(base * 10000 + limit * (performanceHundredths - 5000), 300000);
	if (change > 0 && startScore > RANKME_SCORE_MAX - change)
		return false;

	if (change < 0 && startScore < -change)
		finalScore = startScore < 0 ? startScore : 0;
	else
		finalScore = startScore + change;
	return true;
}
