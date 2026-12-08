//+------------------------------------------------------------------+
//|                                               ExecutionGuard.mqh |
//|     Spread, Session, Volatility Spike, Retry & Error Circuit Breaker |
//+------------------------------------------------------------------+
#property strict

class CExecutionGuard
{
private:
   string m_symbol;
   ulong  m_magic;
   int    m_maxSpreadPts;
   bool   m_useSession;
   int    m_startHour;
   int    m_endHour;
   bool   m_useNewsGuard;
   int    m_newsWindowHours;
   double m_newsSpikeMult;
   int    m_maxConsecErrors;
   int    m_consecErrors;
   int    m_atrH1Handle;

   bool IsHighVolatilitySpike() const
   {
      if(!m_useNewsGuard || m_atrH1Handle == INVALID_HANDLE)
         return false;

      double atrBuf[];
      ArraySetAsSeries(atrBuf, true);
      if(CopyBuffer(m_atrH1Handle, 0, 1, 2, atrBuf) < 2 || atrBuf[1] <= 0.0)
         return false;

      MqlRates h1[];
      ArraySetAsSeries(h1, true);
      if(CopyRates(m_symbol, PERIOD_H1, 1, m_newsWindowHours + 1, h1) < 2)
         return false;

      for(int i = 0; i < ArraySize(h1); i++)
      {
         double barRange = h1[i].high - h1[i].low;
         if(barRange >= m_newsSpikeMult * atrBuf[1])
            return true;
      }
      return false;
   }

public:
   CExecutionGuard() : m_consecErrors(0), m_atrH1Handle(INVALID_HANDLE) {}

   void Init(const string symbol, const ulong magic, const int maxSpreadPts,
             const bool useSession, const int startHour, const int endHour,
             const bool useNewsGuard, const int newsWindowHours, const double newsSpikeMult,
             const int maxConsecErrors)
   {
      m_symbol          = symbol;
      m_magic           = magic;
      m_maxSpreadPts    = maxSpreadPts;
      m_useSession      = useSession;
      m_startHour       = startHour;
      m_endHour         = endHour;
      m_useNewsGuard    = useNewsGuard;
      m_newsWindowHours = newsWindowHours;
      m_newsSpikeMult   = newsSpikeMult;
      m_maxConsecErrors = maxConsecErrors;
      m_consecErrors    = 0;
      m_atrH1Handle     = iATR(m_symbol, PERIOD_H1, 14);
   }

   bool IsHalted(string &reason) const
   {
      if(m_consecErrors >= m_maxConsecErrors)
      {
         reason = StringFormat("Circuit breaker tripped after %d consecutive errors", m_consecErrors);
         return true;
      }
      if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQ_TRADE_ALLOWED))
      {
         reason = "AutoTrading disabled in Terminal or EA";
         return true;
      }
      return false;
   }

   bool CanTradeNow(string &reason) const
   {
      long spread = SymbolInfoInteger(m_symbol, SYMBOL_SPREAD);
      if(spread > m_maxSpreadPts)
      {
         reason = StringFormat("Spread %ld pts exceeds max %d pts", spread, m_maxSpreadPts);
         return false;
      }

      if(m_useSession)
      {
         MqlDateTime dt;
         TimeToStruct(TimeCurrent(), dt);
         bool inWindow = (m_startHour <= m_endHour)
                         ? (dt.hour >= m_startHour && dt.hour < m_endHour)
                         : (dt.hour >= m_startHour || dt.hour < m_endHour);
         if(!inWindow)
         {
            reason = StringFormat("Outside trading session (%02d:00 server time)", dt.hour);
            return false;
         }
      }

      if(IsHighVolatilitySpike())
      {
         reason = "High-volatility / news spike guard active";
         return false;
      }

      return true;
   }

   bool ExecuteOrder(CTrade &trade, const SSignal &sig, const double lots, CTelemetryLogger &logger)
   {
      string comment = StringFormat("MSS_%s_%.1fR", (sig.isBuy ? "BUY" : "SELL"), sig.rr);
      for(int attempt = 1; attempt <= 3; attempt++)
      {
         bool ok = sig.isBuy
                   ? trade.Buy(lots, m_symbol, 0.0, sig.stopLoss, sig.takeProfit, comment)
                   : trade.Sell(lots, m_symbol, 0.0, sig.stopLoss, sig.takeProfit, comment);

         uint retcode = trade.ResultRetcode();
         if(ok && (retcode == TRADE_RETCODE_DONE || retcode == TRADE_RETCODE_PLACED))
         {
            m_consecErrors = 0;
            logger.LogTrade(sig.isBuy ? "BUY" : "SELL", lots, trade.ResultPrice(),
                            sig.stopLoss, sig.takeProfit, sig.rr, trade.ResultOrder());
            return true;
         }

         m_consecErrors++;
         logger.LogError(StringFormat("Attempt %d failed: retcode=%u (%s), consecErr=%d",
                                      attempt, retcode, trade.ResultRetcodeDescription(), m_consecErrors));

         if(retcode == TRADE_RETCODE_INVALID_STOPS ||
            retcode == TRADE_RETCODE_NO_MONEY ||
            retcode == TRADE_RETCODE_MARKET_CLOSED)
            break;

         Sleep(250 * attempt);
      }
      return false;
   }
};
