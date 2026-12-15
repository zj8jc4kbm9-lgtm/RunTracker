#include "VentoRuntime.h"
#include <llama/llama.h>
#include <algorithm>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

struct vento_handle {
    llama_model * model = nullptr;
    llama_context * context = nullptr;
    int32_t context_tokens = 0;
    ~vento_handle() {
        if (context) llama_free(context);
        if (model) llama_model_free(model);
    }
};
namespace {
std::mutex runtime_mutex;
std::once_flag init_flag;
struct LogCapture {
    std::mutex mutex;
    std::string errors;
    ggml_log_callback previous = nullptr;
    void * previous_data = nullptr;
    static void callback(enum ggml_log_level level, const char * text, void * data) {
        if (!text || !data || (level != GGML_LOG_LEVEL_ERROR && level != GGML_LOG_LEVEL_WARN)) return;
        auto * self = static_cast<LogCapture *>(data);
        std::lock_guard<std::mutex> lock(self->mutex);
        self->errors += text;
        if (self->errors.size() > 3500) self->errors.erase(0, self->errors.size() - 3500);
    }
    LogCapture() {
        llama_log_get(&previous, &previous_data);
        llama_log_set(callback, this);
    }
    ~LogCapture() { llama_log_set(previous, previous_data); }
    std::string details() {
        std::lock_guard<std::mutex> lock(mutex);
        return errors;
    }
};
void fail(char ** error, const std::string & message, LogCapture & log) {
    if (!error) return;
    auto detail = log.details();
    *error = strdup((message + (detail.empty() ? "" : "\n" + detail)).c_str());
}
const char * json_grammar = R"VENTOGRAMMAR(root   ::= object
value  ::= object | array | string | number | ("true" | "false" | "null") ws

object ::=
  "{" ws (
            string ":" ws value
    ("," ws string ":" ws value)*
  )? "}" ws

array  ::=
  "[" ws (
            value
    ("," ws value)*
  )? "]" ws

string ::=
  "\"" (
    [^"\\\x7F\x00-\x1F] |
    "\\" (["\\bfnrt] | "u" [0-9a-fA-F]{4}) # escapes
  )* "\"" ws

number ::= ("-"? ([0-9] | [1-9] [0-9]{0,15})) ("." [0-9]+)? ([eE] [-+]? [0-9] [1-9]{0,15})? ws

# Optional space: by convention, applied in this grammar after literal chars when allowed
ws ::= | " " | "\n" [ \t]{0,20}
)VENTOGRAMMAR";
}

extern "C" vento_handle * vento_open(const char * path, int32_t context_tokens, char ** error) {
    std::lock_guard<std::mutex> lock(runtime_mutex);
    if (error) *error = nullptr;
    std::call_once(init_flag, [] { llama_backend_init(); });
    LogCapture log;
    // Prefer Metal; if model/context allocation fails, retry CPU-only.
    for (int layers : { 99, 0 }) {
        auto * h = new vento_handle();
        auto mp = llama_model_default_params();
        mp.n_gpu_layers = layers;
        mp.use_mmap = true;
        mp.load_mtp = false;
        h->model = llama_model_load_from_file(path, mp);
        if (!h->model) { delete h; continue; }
        auto cp = llama_context_default_params();
        cp.n_ctx = context_tokens;
        cp.n_batch = 128;
        cp.n_ubatch = 128;
        cp.n_seq_max = 1;
        cp.n_threads = 4;
        cp.n_threads_batch = 4;
        if (layers == 0) { cp.offload_kqv = false; cp.op_offload = false; }
        h->context = llama_init_from_model(h->model, cp);
        if (!h->context) { delete h; continue; }
        h->context_tokens = context_tokens;
        return h;
    }
    fail(error, "llama.cpp b13041: не удалось загрузить модель (Metal и CPU).", log);
    return nullptr;
}

extern "C" char * vento_generate(vento_handle * h, const char * prompt, int32_t json, int32_t max_tokens, char ** error) {
    std::lock_guard<std::mutex> lock(runtime_mutex);
    if (error) *error = nullptr;
    LogCapture log;
    if (!h || !prompt) { fail(error, "Модель не открыта.", log); return nullptr; }
    const auto * vocab = llama_model_get_vocab(h->model);
    int32_t length = static_cast<int32_t>(strlen(prompt));
    int32_t count = llama_tokenize(vocab, prompt, length, nullptr, 0, false, true);
    if (count >= 0) { fail(error, "Не удалось определить длину запроса.", log); return nullptr; }
    std::vector<llama_token> tokens(-count);
    count = llama_tokenize(vocab, prompt, length, tokens.data(), static_cast<int32_t>(tokens.size()), false, true);
    if (count <= 0 || count >= h->context_tokens - 64) { fail(error, "Запрос слишком длинный для локальной модели.", log); return nullptr; }
    tokens.resize(count);
    llama_memory_clear(llama_get_memory(h->context), true);
    for (int32_t i = 0; i < count; i += 128) {
        int32_t n = std::min<int32_t>(128, count - i);
        if (llama_decode(h->context, llama_batch_get_one(tokens.data() + i, n)) != 0) {
            fail(error, "Ошибка обработки запроса llama.cpp.", log); return nullptr;
        }
    }
    auto * sampler = llama_sampler_chain_init(llama_sampler_chain_default_params());
    if (!sampler) { fail(error, "Не удалось создать sampler.", log); return nullptr; }
    if (json) {
        auto * grammar = llama_sampler_init_grammar(vocab, json_grammar, "root");
        if (!grammar) { llama_sampler_free(sampler); fail(error, "Не удалось создать JSON grammar.", log); return nullptr; }
        llama_sampler_chain_add(sampler, grammar);
    }
    llama_sampler_chain_add(sampler, llama_sampler_init_top_k(20));
    llama_sampler_chain_add(sampler, llama_sampler_init_top_p(0.8f, 1));
    llama_sampler_chain_add(sampler, llama_sampler_init_temp(json ? 0.35f : 0.7f));
    llama_sampler_chain_add(sampler, llama_sampler_init_dist(0xffffffffu));
    std::string output;
    int32_t limit = std::min(max_tokens, h->context_tokens - count - 1);
    for (int32_t i = 0; i < limit; ++i) {
        auto token = llama_sampler_sample(sampler, h->context, -1);
        if (llama_vocab_is_eog(vocab, token)) break;
        char buf[256];
        auto n = llama_token_to_piece(vocab, token, buf, sizeof(buf), 0, false);
        if (n < 0) {
            std::vector<char> big(-n);
            n = llama_token_to_piece(vocab, token, big.data(), static_cast<int32_t>(big.size()), 0, false);
            if (n > 0) output.append(big.data(), n);
        } else if (n > 0) output.append(buf, n);
        if (i + 1 < limit && llama_decode(h->context, llama_batch_get_one(&token, 1)) != 0) {
            llama_sampler_free(sampler);
            fail(error, "Ошибка генерации llama.cpp.", log); return nullptr;
        }
    }
    llama_sampler_free(sampler);
    if (output.empty()) { fail(error, "Модель вернула пустой ответ.", log); return nullptr; }
    return strdup(output.c_str());
}
extern "C" void vento_close(vento_handle * h) {
    std::lock_guard<std::mutex> lock(runtime_mutex);
    delete h;
}
extern "C" void vento_free_string(char * value) { free(value); }
