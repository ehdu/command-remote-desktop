using CommandRemoteDesktop;

public class NetworkQualityTests
{
    static void Repeat(NetworkQuality r, int ms, int factor) { for (int i = 0; i < factor; i++) r.Measure(ms); }

    [Fact] public void AtHomeItRisesToTheMaximum() { var r = new NetworkQuality(); Repeat(r, 1, 60); Assert.Equal(80, r.Mbps); Assert.Equal(4, r.Signal); }
    [Fact] public void AwayFromHomeItDoesNotPassTheInitialValue() { var r = new NetworkQuality(); Repeat(r, 40, 300); Assert.Equal(NetworkQuality.Initial, r.Mbps); }
    [Fact] public void OneIsolatedHiccupDoesNotLowerIt() { var r = new NetworkQuality(); Repeat(r, 30, 5); r.Measure(300); Repeat(r, 30, 5); Assert.Equal(NetworkQuality.Initial, r.Mbps); }
    [Fact] public void ShrinkQueue() { var r = new NetworkQuality(); Repeat(r, 30, 10); Repeat(r, 200, 3); Assert.True(r.Mbps < NetworkQuality.Initial); }
    [Fact] public void FileCopyDoesNotLowerQuality() { var r = new NetworkQuality(); Repeat(r, 30, 10); for (int i = 0; i < 20; i++) Assert.False(r.Measure(400, true)); Assert.Equal(NetworkQuality.Initial, r.Mbps); }
    [Fact] public void NeverGoesBelowTheMinimum() { var r = new NetworkQuality(); Repeat(r, 30, 5); Repeat(r, 3000, 50); Assert.Equal(2, r.Mbps); }
    [Fact] public void NoAnswerShowsZero() { var r = new NetworkQuality(); r.Measure(3500); Assert.Equal(0, r.Signal); }
}

public class SoundReserveTests
{
    [Fact] public void StartsWithSilence() => Assert.Equal((80, 0), new SoundReserve().DidArrive(0, 1000));
    [Fact] public void SoundGapsIncreaseTheReserve() { var r = new SoundReserve(); r.DidArrive(0, 1000); r.DidArrive(0, 1020); Assert.Equal(128, r.Target); for (int i = 0; i < 9; i++) r.DidArrive(0, 1040 + i * 20); Assert.Equal(200, r.Target); }
    [Fact] public void LongPauseIsNotAGap() { var r = new SoundReserve(); r.DidArrive(0, 1000); r.DidArrive(0, 9000); Assert.Equal(80, r.Target); }
    [Fact] public void TooMuchBufferedIsTrimmed() { var r = new SoundReserve(); r.DidArrive(0, 1000); Assert.Equal((0, 520), r.DidArrive(600, 1020)); }
}
