use std::env;
fn main(){
 let os=env::var("CARGO_CFG_TARGET_OS").unwrap();
 let arch=env::var("CARGO_CFG_TARGET_ARCH").unwrap();
 let lib=match (os.as_str(),arch.as_str()){
 ("macos","aarch64")=>"sherpa-onnx-v2.0.4-osx-arm64-shared-no-tts-lib",
 ("linux","x86_64")=>"cross/sherpa-onnx-v2.0.4-linux-x64-shared-no-tts-lib",
 ("windows","x86_64")=>"cross/sherpa-onnx-v2.0.4-win-x64-shared-MT-Release-no-tts-lib",
 _=>panic!("未配置该平台的 sherpa 动态库"),
 };
 let path=env::current_dir().unwrap().join("vendor").join(lib).join("lib");
 println!("cargo:rerun-if-changed=src/bridge.c");
 println!("cargo:rerun-if-changed=vendor/c-api.h");
 cc::Build::new().include("vendor").file("src/bridge.c").define("_CRT_SECURE_NO_WARNINGS",None).compile("bridge");
 println!("cargo:rustc-link-search={}",path.display());
 println!("cargo:rustc-link-lib=dylib=sherpa-onnx-c-api");
 if os=="macos" {println!("cargo:rustc-link-arg=-Wl,-rpath,@executable_path/../Frameworks");}
 if os=="linux" {println!("cargo:rustc-link-arg=-Wl,-rpath,$ORIGIN");}
 if os!="windows" && env::var("PROFILE").unwrap()=="debug"{println!("cargo:rustc-link-arg=-Wl,-rpath,{}",path.display());}
}
