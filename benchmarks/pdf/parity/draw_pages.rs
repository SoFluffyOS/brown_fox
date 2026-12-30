//! corpus LIST OUT LOG WIDTH : draws the first page of every file as PNG.
use flutter_pdfview_engine::*;
use std::{env, fs, io::Write, ptr::null, time::Instant};

fn main() {
    let a: Vec<String> = env::args().collect();
    let width: f32 = a[4].parse().unwrap();
    let mut log = fs::OpenOptions::new().append(true).create(true).open(&a[3]).unwrap();
    for path in fs::read_to_string(&a[1]).unwrap().lines() {
        let name = path.rsplit('/').next().unwrap().trim_end_matches(".pdf");
        writeln!(log, "START {name}").unwrap();
        let start = Instant::now();
        let bytes = fs::read(path).unwrap();
        let doc = unsafe { fpv_open(bytes.as_ptr(), bytes.len(), null(), 0) };
        if doc <= 0 { writeln!(log, "FAIL {name} open {doc}").unwrap(); continue; }
        let n = fpv_page_count(doc);
        if n <= 0 { writeln!(log, "FAIL {name} pages {n}").unwrap(); continue; }
        let mut sizes = vec![0f32; n as usize * 2];
        unsafe { fpv_page_sizes(doc, sizes.as_mut_ptr(), sizes.len()) };
        let scale = width / sizes[0];
        let (w, h) = (width as i32, ((sizes[1] * scale).round() as i32).max(1));
        let mut out = vec![255u8; w as usize * h as usize * 4];
        // In rows of at most 2048 pixels, as the viewer's tiles.
        let (mut y, mut bad) = (0, 0);
        while y < h {
            let part = (h - y).min(2048);
            let from = y as usize * w as usize * 4;
            let to = from + part as usize * w as usize * 4;
            let r = unsafe { fpv_render(doc, 0, scale, 0, y, w, part, 0, 0, out[from..to].as_mut_ptr(), to - from) };
            if r < 0 { bad = r; break; }
            y += part;
        }
        fpv_close(doc);
        if bad < 0 { writeln!(log, "FAIL {name} render {bad}").unwrap(); continue; }
        let f = fs::File::create(format!("{}/{name}.png", a[2])).unwrap();
        let mut png = png::Encoder::new(std::io::BufWriter::new(f), w as u32, h as u32);
        png.set_color(png::ColorType::Rgba);
        png.set_compression(png::Compression::Fast);
        let mut png = png.write_header().unwrap();
        png.write_image_data(&out).unwrap();
        png.finish().unwrap();
        writeln!(log, "OK {name} {}", start.elapsed().as_millis()).unwrap();
    }
}
