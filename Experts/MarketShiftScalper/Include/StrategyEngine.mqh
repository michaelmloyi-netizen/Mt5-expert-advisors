//+------------------------------------------------------------------+
//|                                               StrategyEngine.mqh |
//|     H1 Structure, M15 Zone/Equilibrium, M5 Sweep+Shift+Retrace   |
//+------------------------------------------------------------------+
#property strict

enum EStructureDir
{
   DIR_NONE    = 0,
   DIR_BULLISH = 1,
   DIR_BEARISH = -1
};

struct SSignal
{
   bool     isBuy;
   double   entryPrice;
   double   stopLoss;
   double   takeProfit;
   double   rr;
   datetime barTime;
};

class CStrategyEngine
{
private:
   string          m_symbol;
   ENUM_TIMEFRAMES m_biasTf;
   ENUM_TIMEFRAMES m_zoneTf;
   ENUM_TIMEFRAMES m_entryTf;
   int             m_swingLookback;
   int             m_internalLookback;
   int             m_zoneLookback;
   double          m_minImpulseAtr;
   double          m_zoneBufferAtr;
   bool            m_requireEq;
   double          m_minRr;
   double          m_slBufferAtr;
   bool            m_allowCounterSwing;

   int             m_atrZoneHandle;
   int             m_atrEntryHandle;

   double GetAtr(const int handle, const int shift) const
   {
      double buf[];
      ArraySetAsSeries(buf, true);
      if(CopyBuffer(handle, 0, shift, 1, buf) != 1)
         return 0.0;
      return buf[0];
   }

   EStructureDir DetectStructureDirection(const ENUM_TIMEFRAMES tf, const int lookback) const
   {
      MqlRates rates[];
      ArraySetAsSeries(rates, true);
      int need = lookback + 4;
      if(CopyRates(m_symbol, tf, 1, need, rates) < need)
         return DIR_NONE;

      double highestHigh = rates[1].high;
      double lowestLow   = rates[1].low;
      int    highIdx     = 1;
      int    lowIdx      = 1;

      for(int i = 2; i < need; i++)
      {
         if(rates[i].high > highestHigh) { highestHigh = rates[i].high; highIdx = i; }
         if(rates[i].low  < lowestLow)   { lowestLow   = rates[i].low;  lowIdx  = i; }
      }

      double lastClose = rates[0].close;
      bool brokeHigh = (lastClose > highestHigh && rates[0].open <= highestHigh);
      bool brokeLow  = (lastClose < lowestLow   && rates[0].open >= lowestLow);

      if(brokeHigh && !brokeLow) return DIR_BULLISH;
      if(brokeLow  && !brokeHigh) return DIR_BEARISH;

      if(highIdx < lowIdx && rates[0].close > lowestLow)  return DIR_BULLISH;
      if(lowIdx  < highIdx && rates[0].close < highestHigh) return DIR_BEARISH;
      return DIR_NONE;
   }

   bool FindActiveZone(const bool wantSupply, double &zoneLow, double &zoneHigh, double &eqLow, double &eqHigh) const
   {
      double atr = GetAtr(m_atrZoneHandle, 1);
      if(atr <= 0.0) return false;

      MqlRates rates[];
      ArraySetAsSeries(rates, true);
      int bars = m_zoneLookback + 5;
      if(CopyRates(m_symbol, m_zoneTf, 1, bars, rates) < bars)
         return false;

      double rangeHigh = rates[1].high;
      double rangeLow  = rates[1].low;
      for(int i = 2; i < MathMin(bars, m_swingLookback); i++)
      {
         if(rates[i].high > rangeHigh) rangeHigh = rates[i].high;
         if(rates[i].low  < rangeLow)  rangeLow  = rates[i].low;
      }
      eqLow  = rangeLow;
      eqHigh = rangeHigh;
      double mid = 0.5 * (rangeHigh + rangeLow);

      for(int i = 2; i < bars - 1; i++)
      {
         double body = MathAbs(rates[i].close - rates[i].open);
         if(body < m_minImpulseAtr * atr)
            continue;

         if(wantSupply && rates[i].close < rates[i].open)
         {
            double zHigh = MathMax(rates[i].high, rates[i+1].high) + m_zoneBufferAtr * atr;
            double zLow  = MathMin(rates[i].low,  rates[i].open);
            if(rates[0].close > zHigh)
               continue;
            bool tapped = (rates[0].high >= zLow && rates[1].high >= zLow * 0.999);
            bool inPremium = (!m_requireEq || rates[0].close >= mid);
            if(tapped && inPremium)
            {
               zoneLow  = zLow;
               zoneHigh = zHigh;
               return true;
            }
         }
         else if(!wantSupply && rates[i].close > rates[i].open)
         {
            double zLow  = MathMin(rates[i].low, rates[i+1].low) - m_zoneBufferAtr * atr;
            double zHigh = MathMax(rates[i].high, rates[i].open);
            if(rates[0].close < zLow)
               continue;
            bool tapped = (rates[0].low <= zHigh && rates[1].low <= zHigh * 1.001);
            bool inDiscount = (!m_requireEq || rates[0].close <= mid);
            if(tapped && inDiscount)
            {
               zoneLow  = zLow;
               zoneHigh = zHigh;
               return true;
            }
         }
      }
      return false;
   }

public:
   CStrategyEngine() : m_atrZoneHandle(INVALID_HANDLE), m_atrEntryHandle(INVALID_HANDLE) {}

   bool Init(const string symbol, const ENUM_TIMEFRAMES biasTf, const ENUM_TIMEFRAMES zoneTf,
             const ENUM_TIMEFRAMES entryTf, const int swingLb, const int internalLb,
             const int zoneLb, const double minImpulseAtr, const double zoneBufAtr,
             const bool reqEq, const double minRr, const double slBufAtr,
             const bool allowCounterSwing)
   {
      m_symbol            = symbol;
      m_biasTf            = biasTf;
      m_zoneTf            = zoneTf;
      m_entryTf           = entryTf;
      m_swingLookback     = swingLb;
      m_internalLookback  = internalLb;
      m_zoneLookback      = zoneLb;
      m_minImpulseAtr     = minImpulseAtr;
      m_zoneBufferAtr     = zoneBufAtr;
      m_requireEq         = reqEq;
      m_minRr             = minRr;
      m_slBufferAtr       = slBufAtr;
      m_allowCounterSwing = allowCounterSwing;

      m_atrZoneHandle  = iATR(m_symbol, m_zoneTf, 14);
      m_atrEntryHandle = iATR(m_symbol, m_entryTf, 14);
      return (m_atrZoneHandle != INVALID_HANDLE && m_atrEntryHandle != INVALID_HANDLE);
   }

   void Deinit()
   {
      if(m_atrZoneHandle  != INVALID_HANDLE) IndicatorRelease(m_atrZoneHandle);
      if(m_atrEntryHandle != INVALID_HANDLE) IndicatorRelease(m_atrEntryHandle);
   }

   double GetEntryAtr() const { return GetAtr(m_atrEntryHandle, 1); }

   bool EvaluateSignal(SSignal &outSignal)
   {
      EStructureDir swingDir    = DetectStructureDirection(m_biasTf, m_swingLookback);
      EStructureDir internalDir = DetectStructureDirection(m_zoneTf, m_internalLookback);

      if(swingDir == DIR_NONE && internalDir == DIR_NONE)
         return false;

      int tradeDir = 0;
      if(swingDir == internalDir && swingDir != DIR_NONE)
         tradeDir = (int)swingDir;
      else if(m_allowCounterSwing && internalDir != DIR_NONE && swingDir != DIR_NONE)
         tradeDir = (int)internalDir;
      else if(swingDir != DIR_NONE && internalDir == DIR_NONE)
         tradeDir = (int)swingDir;
      else
         return false;

      bool wantSell = (tradeDir < 0);
      double zLow = 0.0, zHigh = 0.0, eqLow = 0.0, eqHigh = 0.0;
      if(!FindActiveZone(wantSell, zLow, zHigh, eqLow, eqHigh))
         return false;

      MqlRates m5[];
      ArraySetAsSeries(m5, true);
      int needM5 = m_internalLookback + 4;
      if(CopyRates(m_symbol, m_entryTf, 1, needM5, m5) < needM5)
         return false;

      double entryAtr = GetAtr(m_atrEntryHandle, 1);
      if(entryAtr <= 0.0) return false;

      int digits = (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS);
      MqlTick tick;
      if(!SymbolInfoTick(m_symbol, tick)) return false;

      double priorHigh = m5[2].high;
      double priorLow  = m5[2].low;
      for(int i = 3; i < needM5; i++)
      {
         if(m5[i].high > priorHigh) priorHigh = m5[i].high;
         if(m5[i].low  < priorLow)  priorLow  = m5[i].low;
      }

      if(wantSell)
      {
         bool sweptHigh = (m5[1].high > priorHigh || m5[2].high > priorHigh);
         bool shiftedDown = (m5[1].close < priorLow && m5[1].close < m5[1].open);
         if(!sweptHigh || !shiftedDown) return false;

         double entry = NormalizeDouble(tick.bid, digits);
         double sl    = NormalizeDouble(MathMax(m5[1].high, zHigh) + m_slBufferAtr * entryAtr, digits);
         double risk  = sl - entry;
         if(risk <= 0.0) return false;

         double tp = NormalizeDouble(entry - (risk * m_minRr), digits);
         outSignal.isBuy      = false;
         outSignal.entryPrice = entry;
         outSignal.stopLoss   = sl;
         outSignal.takeProfit = tp;
         outSignal.rr         = (entry - tp) / risk;
         outSignal.barTime    = m5[1].time;
         return (outSignal.rr >= m_minRr);
      }
      else
      {
         bool sweptLow  = (m5[1].low < priorLow || m5[2].low < priorLow);
         bool shiftedUp = (m5[1].close > priorHigh && m5[1].close > m5[1].open);
         if(!sweptLow || !shiftedUp) return false;

         double entry = NormalizeDouble(tick.ask, digits);
         double sl    = NormalizeDouble(MathMin(m5[1].low, zLow) - m_slBufferAtr * entryAtr, digits);
         double risk  = entry - sl;
         if(risk <= 0.0) return false;

         double tp = NormalizeDouble(entry + (risk * m_minRr), digits);
         outSignal.isBuy      = true;
         outSignal.entryPrice = entry;
         outSignal.stopLoss   = sl;
         outSignal.takeProfit = tp;
         outSignal.rr         = (tp - entry) / risk;
         outSignal.barTime    = m5[1].time;
         return (outSignal.rr >= m_minRr);
      }
   }
};
