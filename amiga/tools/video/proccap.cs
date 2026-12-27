// proccap <pid> <out.raw> : records the audio of one process (and its children) only, with
// Windows process loopback, as 48 kHz 16-bit stereo raw PCM. Writes <out.raw>.t with the UTC time
// (microseconds since 1970) of the first sample. Stops when the process exits or <out.raw>.stop appears.
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;

[ComImport, Guid("41D949AB-9862-444A-80F6-C261334DA5EB"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IActivateAudioInterfaceCompletionHandler { void ActivateCompleted(IActivateAudioInterfaceAsyncOperation op); }

[ComImport, Guid("72A22D78-CDE4-431D-B8CC-843A71199B6D"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IActivateAudioInterfaceAsyncOperation { void GetActivateResult(out int hr, [MarshalAs(UnmanagedType.IUnknown)] out object iface); }

[ComImport, Guid("94ea2b94-e9cc-49e0-c0ff-ee64ca8f5b90"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAgileObject { }

[ComImport, Guid("1CB9AD4C-DBFA-4c32-B178-C2F568A703B2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioClient {
  void Initialize(int shareMode, uint flags, long bufferDuration, long periodicity, IntPtr format, IntPtr sessionGuid);
  void GetBufferSize(out uint frames);
  void GetStreamLatency(out long latency);
  void GetCurrentPadding(out uint padding);
  void IsFormatSupported(int shareMode, IntPtr format, out IntPtr closest);
  void GetMixFormat(out IntPtr format);
  void GetDevicePeriod(out long def, out long min);
  void Start();
  void Stop();
  void Reset();
  void SetEventHandle(IntPtr handle);
  void GetService([MarshalAs(UnmanagedType.LPStruct)] Guid riid, [MarshalAs(UnmanagedType.IUnknown)] out object service);
}

[ComImport, Guid("C8ADBD64-E71E-48a0-A4DE-185C395CD317"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioCaptureClient {
  void GetBuffer(out IntPtr data, out uint frames, out uint flags, out ulong devPos, out ulong qpcPos);
  void ReleaseBuffer(uint frames);
  void GetNextPacketSize(out uint frames);
}

class Handler : IActivateAudioInterfaceCompletionHandler, IAgileObject {
  public ManualResetEvent Done = new ManualResetEvent(false);
  public object Client; public int Hr;
  public void ActivateCompleted(IActivateAudioInterfaceAsyncOperation op) {
    op.GetActivateResult(out Hr, out Client); Done.Set();
  }
}

static class ProcCap {
  [DllImport("Mmdevapi.dll", ExactSpelling = true, PreserveSig = false)]
  static extern void ActivateAudioInterfaceAsync([MarshalAs(UnmanagedType.LPWStr)] string path,
    [MarshalAs(UnmanagedType.LPStruct)] Guid riid, IntPtr parameters,
    IActivateAudioInterfaceCompletionHandler handler, out IActivateAudioInterfaceAsyncOperation op);
  [DllImport("kernel32.dll")] static extern void GetSystemTimePreciseAsFileTime(out long ft);
  [DllImport("kernel32.dll")] static extern bool QueryPerformanceCounter(out long c);
  [DllImport("kernel32.dll")] static extern bool QueryPerformanceFrequency(out long f);

  [MTAThread]
  static int Main(string[] args) {
    int pid = int.Parse(args[0]); string outPath = args[1];
    // AUDIOCLIENT_ACTIVATION_PARAMS: type 1 = process loopback, the pid, mode 0 = include its tree
    IntPtr ap = Marshal.AllocHGlobal(12);
    Marshal.WriteInt32(ap, 0, 1); Marshal.WriteInt32(ap, 4, pid); Marshal.WriteInt32(ap, 8, 0);
    IntPtr pv = Marshal.AllocHGlobal(24);           // PROPVARIANT, VT_BLOB
    for (int i = 0; i < 24; i += 4) Marshal.WriteInt32(pv, i, 0);
    Marshal.WriteInt16(pv, 0, 65); Marshal.WriteInt32(pv, 8, 12); Marshal.WriteIntPtr(pv, 16, ap);
    var h = new Handler(); IActivateAudioInterfaceAsyncOperation op;
    ActivateAudioInterfaceAsync("VAD\\Process_Loopback", typeof(IAudioClient).GUID, pv, h, out op);
    h.Done.WaitOne();
    if (h.Hr != 0) { Console.Error.WriteLine("activate failed 0x" + h.Hr.ToString("X8")); return 1; }
    var client = (IAudioClient)h.Client;
    IntPtr wf = Marshal.AllocHGlobal(18);           // WAVEFORMATEX: PCM 2ch 48000 16-bit
    Marshal.WriteInt16(wf, 0, 1); Marshal.WriteInt16(wf, 2, 2); Marshal.WriteInt32(wf, 4, 48000);
    Marshal.WriteInt32(wf, 8, 48000 * 4); Marshal.WriteInt16(wf, 12, 4); Marshal.WriteInt16(wf, 14, 16);
    Marshal.WriteInt16(wf, 16, 0);
    // loopback | event callback | autoconvert pcm
    client.Initialize(0, 0x00020000u | 0x00040000u | 0x80000000u, 2000000, 0, wf, IntPtr.Zero);
    var ev = new AutoResetEvent(false);
    client.SetEventHandle(ev.SafeWaitHandle.DangerousGetHandle());
    object svc; client.GetService(typeof(IAudioCaptureClient).GUID, out svc);
    var cap = (IAudioCaptureClient)svc;
    long freq; QueryPerformanceFrequency(out freq);
    var proc = System.Diagnostics.Process.GetProcessById(pid);
    bool first = true; long total = 0; byte[] buf = new byte[0];
    using (var fs = new FileStream(outPath, FileMode.Create)) {
      client.Start();
      Console.Error.WriteLine("recording pid " + pid);
      while (!proc.HasExited && !File.Exists(outPath + ".stop")) {
        ev.WaitOne(200);
        uint n; cap.GetNextPacketSize(out n);
        while (n > 0) {
          IntPtr data; uint frames, flags; ulong dp, qp;
          cap.GetBuffer(out data, out frames, out flags, out dp, out qp);
          int bytes = (int)frames * 4;
          if (buf.Length < bytes) buf = new byte[bytes];
          if ((flags & 2) != 0) Array.Clear(buf, 0, bytes); else Marshal.Copy(data, buf, 0, bytes);
          if (first) {                               // when the first sample was heard, in UTC
            long ft, qc; GetSystemTimePreciseAsFileTime(out ft); QueryPerformanceCounter(out qc);
            long qcNow100 = (long)(qc * (10000000.0 / freq));
            long ft0 = ft - (qcNow100 - (long)qp);
            long us = (ft0 - 116444736000000000L) / 10;
            File.WriteAllText(outPath + ".t", us.ToString());
            first = false;
          }
          fs.Write(buf, 0, bytes); total += frames;
          cap.ReleaseBuffer(frames);
          cap.GetNextPacketSize(out n);
        }
      }
      client.Stop();
    }
    Console.Error.WriteLine("frames " + total + " (" + (total / 48000.0).ToString("0.0") + " s)");
    return 0;
  }
}
