/* Wire format mirrors CoreBLE/FuzionProtocolCodec.swift. */
const Fuzion = (() => {
  const ids = Object.freeze({
    service: "09d23fae-90e6-44c2-95b6-0b3d0f1abf25",
    auth: "8d4675a5-b5fa-42b2-b587-0ee71c46b709",
    config: "e8d06e2a-c987-48f8-93a8-4d18d56b4337",
    bamkey: "421e00f3-ae76-4c49-ab6e-39e4df4a5333",
    telemetry: ["c1db6a7b-870c-47f1-9746-758c32aaac77","0ec9a5a3-8ac3-4582-92f3-1666421f323d","421e00f3-ae76-4c49-ab6e-39e4df4a5333","015c6ec6-23c1-4614-b451-65465b06fbb7","b141a892-3815-4206-8116-bb052ff5ab82"]
  });
  const encoder = new TextEncoder(), decoder = new TextDecoder();
  function crc32(bytes) {
    let crc = 0xffffffff;
    for (const byte of bytes) {
      crc ^= byte;
      for (let i=0;i<8;i++) crc = (crc >>> 1) ^ ((crc & 1) ? 0xedb88320 : 0);
    }
    return (crc ^ 0xffffffff) >>> 0;
  }
  function command(key, args=[]) {
    if (!/^[A-Z0-9]{4}$/.test(key) || args.some(a => /[\r\n]/.test(String(a)))) throw Error("Invalid command");
    return key+" "+args.join(" ");
  }
  function frame(commandText) {
    const payload=encoder.encode(commandText), bytes=new Uint8Array(payload.length+14);
    bytes.set(encoder.encode("fUzIoN")); bytes.set(payload,10);
    const view=new DataView(bytes.buffer);
    view.setUint32(6,bytes.length,true);
    view.setUint32(bytes.length-4,crc32(bytes.subarray(0,bytes.length-4)),true);
    return bytes;
  }
  function length(bytes) { return bytes.length >= 10 ? new DataView(bytes.buffer,bytes.byteOffset,bytes.byteLength).getUint32(6,true) : null; }
  function decode(bytes) {
    if (bytes.length<14 || decoder.decode(bytes.subarray(0,6))!=="fUzIoN" || length(bytes)!==bytes.length) throw Error("Invalid frame");
    const view=new DataView(bytes.buffer,bytes.byteOffset,bytes.byteLength);
    if (view.getUint32(bytes.length-4,true)!==crc32(bytes.subarray(0,bytes.length-4))) throw Error("CRC mismatch");
    return decoder.decode(bytes.subarray(10,bytes.length-4));
  }
  function validSession(bytes) { return bytes.length===16 && bytes.some(b=>b!==0) && !(bytes.subarray(0,15).every(b=>b===0) && bytes[15]===1); }
  function hex(bytes) { return Array.from(bytes,b=>b.toString(16).padStart(2,"0").toUpperCase()).join(" "); }
  return {ids,crc32,command,frame,length,decode,validSession,hex};
})();
if (typeof module !== "undefined" && module.exports) module.exports=Fuzion;
