configuration StreamAppC {
    provides interface StreamApp;
    uses interface Transport;
}

implementation {
    components StreamAppP;
    components new TimerMilliC() as AppTimer;
    StreamApp = StreamAppP;
    StreamAppP.Transport = Transport;
    StreamAppP.AppTimer -> AppTimer;
}
