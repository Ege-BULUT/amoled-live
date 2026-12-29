package com.egebulut.amoledlive

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import java.security.KeyPairGenerator
import java.security.Signature
import java.util.Base64
import java.util.zip.Deflater

class PackageTest {
    private val json = """{"format":1,"id":"test-one","draws":"cells","rows":60,"fps":30,"params":[
        {"name":"speed","label":"Speed","type":"float","default":0.5,"min":0,"max":1},
        {"name":"tint","label":"Tint","type":"color","default":"#ff8000"},
        {"name":"on","label":"On","type":"bool","default":true}]}"""
    private val files = mapOf("wallpaper.json" to json.toByteArray(), "gles/cells" to ByteArray(5000) { (it * 7).toByte() })

    private fun refuses(part: String, work: () -> Unit) {
        val e = assertThrows(IllegalArgumentException::class.java) { work() }
        assertTrue("expected '$part', got '${e.message}'", e.message!!.contains(part))
    }

    @Test
    fun `package survives the round trip`() {
        val back = Package.unpack(Package.pack(files))
        assertEquals(files.keys, back.keys)
        files.forEach { (name, data) -> assertArrayEquals(data, back[name]) }
    }

    @Test
    fun `any changed byte is refused`() {
        val good = Package.pack(files)
        for (at in listOf(0, 9, 41, good.size - 1)) {
            val bad = good.clone().also { it[at] = (it[at].toInt() xor 1).toByte() }
            assertThrows("byte $at", IllegalArgumentException::class.java) { Package.unpack(bad) }
        }
        refuses("not an .amoled package") { Package.unpack("AMOLED1\n".toByteArray()) }
    }

    @Test
    fun `foreign names are refused`() {
        for (name in listOf("../evil.sh", "gles/other", "classes.dex", "")) {
            refuses("unexpected file") { Package.unpack(Package.pack(mapOf(name to byteArrayOf(1)))) }
        }
    }

    @Test
    fun `a deflate bomb stops at the limit`() {
        val deflater = Deflater(9, true).apply { setInput(ByteArray(40 shl 20)); finish() }
        val packed = ByteArray(1 shl 20)
        val bomb = packed.copyOf(deflater.deflate(packed))
        refuses("larger than 32 MB") { Package.inflate(bomb, 0, Package.MAX_UNPACKED) }
    }

    @Test
    fun `only the right key and the right data verify`() {
        val generator = KeyPairGenerator.getInstance("Ed25519")
        val pair = generator.generateKeyPair()
        val raw = { key: java.security.PublicKey -> key.encoded.takeLast(32).toByteArray() }
        val signature = Signature.getInstance("Ed25519").run { initSign(pair.private); update("index".toByteArray()); sign() }
        assertTrue(Package.verify(raw(pair.public), "index".toByteArray(), signature))
        assertFalse(Package.verify(raw(pair.public), "indeX".toByteArray(), signature))
        assertFalse(Package.verify(raw(generator.generateKeyPair().public), "index".toByteArray(), signature))
        assertFalse(Package.verify(raw(pair.public), "index".toByteArray(), ByteArray(10)))
    }

    @Test
    fun `sliders stay inside the author's limits`() {
        val m = Manifest(JSONObject(json))
        val values = m.uniforms(JSONObject("""{"speed":1,"on":false}"""))
        assertEquals(1f, values[0][0])
        assertEquals(128 / 255f, values[1][1])
        assertEquals(0f, values[2][0])
        refuses("speed") { m.uniforms(JSONObject("""{"speed":2}""")) }
        refuses("tint") { m.uniforms(JSONObject("""{"tint":"red"}""")) }
        refuses("bad wallpaper.json") { Manifest(JSONObject(json).put("id", "../etc")) }
        refuses("needs rows") { Manifest(JSONObject(json).also { it.remove("rows") }) }
    }

    /** The gallery that `amoled index` built, when there is one: the Rust and Kotlin sides must agree. */
    @Test
    fun `the real gallery verifies and unpacks`() {
        val dist = File("../../dist")
        assumeTrue(File(dist, "index.sig").exists())
        val decode = { f: File -> Base64.getDecoder().decode(f.readText().trim()) }
        val index = File(dist, "index.json").readBytes()
        assertTrue(Package.verify(decode(File("../../player/runtime/trusted.pub")), index, decode(File(dist, "index.sig"))))
        val all = JSONObject(String(index)).getJSONArray("wallpapers")
        for (i in 0 until all.length()) {
            val entry = all.getJSONObject(i)
            val id = entry.getJSONObject("manifest").getString("id")
            val bytes = File(dist, "p/$id.amoled").readBytes()
            assertEquals(entry.getString("sha256"), Package.sha256(bytes))
            assertEquals(id, Manifest.of(Package.unpack(bytes)).id)
        }
        assertTrue(all.length() > 0)
    }

    @Test
    fun `only a newer release counts`() {
        val list = "aa  amoled-live-0.10.0-mac.dmg\nbb  amoled-live-0.10.0-android.apk\n"
        assertEquals("0.10.0" to "bb", Update.newer(list, "0.9.9"))
        for (own in listOf("0.10.0", "0.10.1", "1.0.0")) assertNull(Update.newer(list, own))
        assertNull(Update.newer(list.replace("0.10.0", "../../0.11.0"), "0.9.9"))
        assertNull(Update.newer("", "0.9.9"))
    }
}
