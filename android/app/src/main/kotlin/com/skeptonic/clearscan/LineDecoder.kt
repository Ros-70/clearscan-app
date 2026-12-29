package com.skeptonic.clearscan

import kotlin.math.ln
import kotlin.math.max

/**
 * Turns the reader network's scores for a line into text, using a dictionary to
 * settle words it wasn't sure of. Confidently read words, numbers and names
 * stay exactly as written.
 *
 * [letters] are the network's characters from 1 up (0 means "nothing here").
 * [words] is the dictionary: a number on its own line says how rare the words
 * below it are.
 */
class LineDecoder(private val letters: List<String>, words: List<String>) {
    private val space = letters.indexOf(" ") + 1
    private val lower = IntArray(SPELLING.length) { letters.indexOf(SPELLING[it].toString()) + 1 }
    private val upper = IntArray(SPELLING.length) { letters.indexOf(SPELLING[it].uppercase()) + 1 }

    // The dictionary as a tree of letters, in flat arrays: node 0 is the start.
    private val letter: IntArray
    private val parent: IntArray
    private val firstChild: IntArray
    private val nextSibling: IntArray
    private val rarity: FloatArray

    init {
        val size = words.sumOf { it.length } + 1
        val letter = IntArray(size)
        val parent = IntArray(size)
        val firstChild = IntArray(size)
        val nextSibling = IntArray(size)
        val rarity = FloatArray(size) { NOT_A_WORD }
        var used = 1
        var cost = 0f
        for (word in words) {
            word.toFloatOrNull()?.let { cost = it }
            val spelling = word.map { SPELLING.indexOf(it) }
            if (word.isEmpty() || -1 in spelling) continue
            var node = 0
            for (c in spelling) {
                var child = firstChild[node]
                while (child != 0 && letter[child] != c) child = nextSibling[child]
                if (child == 0) {
                    child = used++
                    letter[child] = c
                    parent[child] = node
                    nextSibling[child] = firstChild[node]
                    firstChild[node] = child
                }
                node = child
            }
            if (rarity[node] == NOT_A_WORD) rarity[node] = cost
        }
        this.letter = letter.copyOf(used)
        this.parent = parent.copyOf(used)
        this.firstChild = firstChild.copyOf(used)
        this.nextSibling = nextSibling.copyOf(used)
        this.rarity = rarity.copyOf(used)
    }

    private class Letter(val slice: Int, val text: String)

    /** [scores] holds, for each narrow slice of the line, how likely each letter is (0..1). */
    fun decode(scores: FloatArray): String {
        val count = letters.size + 1
        val slices = scores.size / count
        val words = ArrayList<List<Letter>>()
        var word = ArrayList<Letter>()
        var before = 0
        for (slice in 0 until slices) {
            var best = 0
            for (i in 1 until count) if (scores[slice * count + i] > scores[slice * count + best]) best = i
            // Repeats of a letter are one letter unless a "nothing" separates them.
            if (best == space) {
                if (word.isNotEmpty()) words += word
                word = ArrayList()
            } else if (best != 0 && best != before) {
                word += Letter(slice, letters[best - 1])
            }
            before = best
        }
        if (word.isNotEmpty()) words += word
        return words.joinToString(" ") { settle(it, scores, slices, count) }
    }

    /** The word as read, or the dictionary word it was very nearly read as. */
    private fun settle(word: List<Letter>, scores: FloatArray, slices: Int, count: Int): String {
        val read = word.joinToString("") { it.text }
        val start = word.indexOfFirst { it.text.isLatin() }
        val end = word.indexOfLast { it.text.isLatin() }
        if (end - start < 1 || start < 0) return read
        val core = word.subList(start, end + 1).joinToString("") { it.text }
        if (!core.all { it.toString().isLatin() || it in "'’-" }) return read
        if (isWord(core.lowercase().replace('’', '\''))) return read

        val from = if (start > 0) word[start - 1].slice + 1 else max(0, word[0].slice - 3)
        val to = if (end + 1 < word.size) word[end + 1].slice else minOf(slices, word.last().slice + 4)
        var asRead = 0f
        for (t in from until to) {
            var best = 0f
            for (i in 0 until count) best = max(best, scores[t * count + i])
            asRead += log(best)
        }
        val (match, score) = closest(scores, from, to, count) ?: return read
        if (score < asRead - DOUBT) return read
        val cased = when {
            core.all { it.isUpperCase() || !it.isLetter() } -> match.uppercase()
            core[0].isUpperCase() -> match.replaceFirstChar { it.uppercase() }
            else -> match
        }
        return read.substring(0, start) + cased + read.substring(read.length - (word.size - 1 - end))
    }

    private fun String.isLatin() = length == 1 && (this[0] in 'a'..'z' || this[0] in 'A'..'Z')

    private fun isWord(word: String): Boolean {
        var node = 0
        for (c in word) {
            val wanted = SPELLING.indexOf(c)
            node = firstChild[node]
            while (node != 0 && letter[node] != wanted) node = nextSibling[node]
            if (node == 0) return false
        }
        return rarity[node] != NOT_A_WORD
    }

    /** Walks every dictionary word through the slices at once, dropping those that fall far behind. */
    private fun closest(scores: FloatArray, from: Int, to: Int, count: Int): Pair<String, Float>? {
        // Two states per letter: just written (2n), and followed by nothing (2n + 1).
        var now = HashMap<Int, Float>().apply { put(1, 0f) }
        val written = FloatArray(SPELLING.length)
        for (t in from until to) {
            val nothing = log(scores[t * count])
            for (i in written.indices) written[i] = log(max(scores[t * count + lower[i]], scores[t * count + upper[i]]))
            val next = HashMap<Int, Float>(now.size * 4)
            fun offer(state: Int, score: Float) {
                val old = next[state]
                if (old == null || score > old) next[state] = score
            }
            for ((state, score) in now) {
                val node = state shr 1
                val resting = state and 1 == 1
                offer(node * 2 + 1, score + nothing)
                if (!resting) offer(state, score + written[letter[node]])
                var child = firstChild[node]
                while (child != 0) {
                    if (resting || letter[child] != letter[node]) offer(child * 2, score + written[letter[child]])
                    child = nextSibling[child]
                }
            }
            val cut = next.values.max() - BEAM
            now = HashMap()
            val kept = next.entries.filter { it.value > cut }
            for (e in if (kept.size > MOST) kept.sortedByDescending { it.value }.take(MOST) else kept) now[e.key] = e.value
        }
        val best = now.entries.filter { rarity[it.key shr 1] != NOT_A_WORD }.maxByOrNull { it.value - rarity[it.key shr 1] } ?: return null
        var node = best.key shr 1
        val score = best.value - rarity[node]
        val word = StringBuilder()
        while (node != 0) {
            word.append(SPELLING[letter[node]])
            node = parent[node]
        }
        return word.reverse().toString() to score
    }

    private fun log(p: Float) = ln(max(p, 1e-7f))

    private companion object {
        const val SPELLING = "abcdefghijklmnopqrstuvwxyz'-"
        const val NOT_A_WORD = Float.MAX_VALUE
        const val DOUBT = 7f
        const val BEAM = 14f
        const val MOST = 400
    }
}
