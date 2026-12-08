//+------------------------------------------------------------------+
//|                                                  RiskManager.mqh |
//|     Position Sizing, Daily Loss/Profit Locks, BE & Trailing Stop |
//+------------------------------------------------------------------+
#property strict

class CRiskManager
{
private:
   string m_symbol;
   ulong  m_magic;
   bool   m_useDynamicRisk;
   double m_riskPct;
   double m_fixedLot;
   double m_maxLot;
   int    m_maxOpenTrades;
   int    m_maxDailyTrades;
   double m_maxDailyLossPct;
   double m_maxDailyProfitPct;

   int    m_dayKey;
   double m_dayStartEquity;
   int    m_tradesOpenedToday;

   int ComputeDayKey(const datetime t) const
   {
      MqlDateTime dt;
      TimeToStruct(t, dt);
      return dt.year * 10000 + dt.mon * 100 + dt.day;
   }

   int CountMyOpenPositions() const
   {
      int cnt = 0;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0) continue;
         if(PositionGetString(POSITION_SYMBOL) == m_symbol &&
            (ulong)PositionGetInteger(POSITION_MAGIC) == m_magic)
            cnt++;
      }
      return cnt;
   }

public:
   void Init(const string symbol, const ulong magic, const bool useDynamicRisk,
             const double riskPct, const double fixedLot, const double maxLot,
             const int maxOpenTrades, const int maxDailyTrades,
             const double maxDailyLossPct, const double maxDailyProfitPct)
   {
      m_symbol            = symbol;
      m_magic             = magic;
      m_useDynamicRisk    = useDynamicRisk;
      m_riskPct           = riskPct;
      m_fixedLot          = fixedLot;
      m_maxLot            = maxLot;
      m_maxOpenTrades     = maxOpenTrades;
      m_maxDailyTrades    = maxDailyTrades;
      m_maxDailyLossPct   = maxDailyLossPct;
      m_maxDailyProfitPct = maxDailyProfitPct;
      m_dayKey            = -1;
      m_dayStartEquity    = AccountInfoDouble(ACCOUNT_EQUITY);
      m_tradesOpenedToday = 0;
   }

   void SyncDailyState()
   {
      int key = ComputeDayKey(TimeCurrent());
      if(key != m_dayKey)
      {
         m_dayKey            = key;
         m_dayStartEquity    = AccountInfoDouble(ACCOUNT_EQUITY);
         m_tradesOpenedToday = 0;
      }
   }

   void RecordTradeOpened() { m_tradesOpenedToday++; }

   double NormalizeVolume(const double rawLots) const
   {
      double minLot  = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MIN);
      double maxLot  = MathMin(SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MAX), m_maxLot);
      double stepLot = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_STEP);
      if(stepLot <= 0.0) stepLot = 0.01;

      double clamped = MathMax(minLot, MathMin(maxLot, rawLots));
      double steps   = MathFloor((clamped - minLot) / stepLot + 1e-9);
      double norm    = minLot + steps * stepLot;
      return NormalizeDouble(norm, 2);
   }

   double CalculateLotSize(const double entryPrice, const double stopLoss) const
   {
      if(!m_useDynamicRisk)
         return NormalizeVolume(m_fixedLot);

      double equity = AccountInfoDouble(ACCOUNT_EQUITY);
      double riskMoney = equity * (m_riskPct / 100.0);
      double priceDiff = MathAbs(entryPrice - stopLoss);
      double tickSize  = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_SIZE);
      double tickVal   = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_VALUE);

      if(priceDiff <= 0.0 || tickSize <= 0.0 || tickVal <= 0.0)
         return NormalizeVolume(m_fixedLot);

      double ticks = priceDiff / tickSize;
      double lossPerLot = ticks * tickVal;
      if(lossPerLot <= 0.0)
         return NormalizeVolume(m_fixedLot);

      return NormalizeVolume(riskMoney / lossPerLot);
   }

   bool CanOpenNewTrade(string &reason) const
   {
      if(CountMyOpenPositions() >= m_maxOpenTrades)
      {
         reason = "Max concurrent EA positions reached";
         return false;
      }
      if(m_tradesOpenedToday >= m_maxDailyTrades)
      {
         reason = "Max daily trade count reached";
         return false;
      }

      double equity = AccountInfoDouble(ACCOUNT_EQUITY);
      if(m_dayStartEquity > 0.0)
      {
         double pnlPct = ((equity - m_dayStartEquity) / m_dayStartEquity) * 100.0;
         if(pnlPct <= -MathAbs(m_maxDailyLossPct))
         {
            reason = StringFormat("Max daily loss hit (%.2f%%)", pnlPct);
            return false;
         }
         if(m_maxDailyProfitPct > 0.0 && pnlPct >= m_maxDailyProfitPct)
         {
            reason = StringFormat("Max daily profit target locked (%.2f%%)", pnlPct);
            return false;
         }
      }
      return true;
   }

   void ManageOpenPositions(CTrade &trade, const double entryAtr,
                            const bool useBE, const double beAtR, const double bePadPts,
                            const bool useTrail, const double trailStartR, const double trailStepAtr,
                            CTelemetryLogger &logger)
   {
      double point = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      int digits   = (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS);
      MqlTick tick;
      if(!SymbolInfoTick(m_symbol, tick)) return;

      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if((ulong)PositionGetInteger(POSITION_MAGIC) != m_magic) continue;

         long posType  = PositionGetInteger(POSITION_TYPE);
         double openPx = PositionGetDouble(POSITION_PRICE_OPEN);
         double curSl  = PositionGetDouble(POSITION_SL);
         double curTp  = PositionGetDouble(POSITION_TP);
         if(curSl <= 0.0) continue;

         double initRisk = MathAbs(openPx - curSl);
         if(initRisk <= 0.0) continue;

         if(posType == POSITION_TYPE_BUY)
         {
            double rNow = (tick.bid - openPx) / initRisk;
            double newSl = curSl;

            if(useBE && rNow >= beAtR)
            {
               double bePx = NormalizeDouble(openPx + bePadPts * point, digits);
               if(bePx > newSl) newSl = bePx;
            }
            if(useTrail && rNow >= trailStartR && entryAtr > 0.0)
            {
               double trailPx = NormalizeDouble(tick.bid - trailStepAtr * entryAtr, digits);
               if(trailPx > newSl && trailPx < tick.bid) newSl = trailPx;
            }
            if(newSl > curSl && trade.PositionModify(ticket, newSl, curTp))
               logger.LogInfo(StringFormat("BUY #%I64u SL updated %.5f -> %.5f", ticket, curSl, newSl));
         }
         else if(posType == POSITION_TYPE_SELL)
         {
            double rNow = (openPx - tick.ask) / initRisk;
            double newSl = curSl;

            if(useBE && rNow >= beAtR)
            {
               double bePx = NormalizeDouble(openPx - bePadPts * point, digits);
               if(curSl == 0.0 || bePx < newSl) newSl = bePx;
            }
            if(useTrail && rNow >= trailStartR && entryAtr > 0.0)
            {
               double trailPx = NormalizeDouble(tick.ask + trailStepAtr * entryAtr, digits);
               if((curSl == 0.0 || trailPx < newSl) && trailPx > tick.ask) newSl = trailPx;
            }
            if(newSl != curSl && trade.PositionModify(ticket, newSl, curTp))
               logger.LogInfo(StringFormat("SELL #%I64u SL updated %.5f -> %.5f", ticket, curSl, newSl));
         }
      }
   }
};
